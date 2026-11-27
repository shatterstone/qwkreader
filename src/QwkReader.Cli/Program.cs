using System.Diagnostics;
using System.IO.Compression;
using System.Text;
using QwkReader.Core.Packets;
using QwkReader.Core.Replies;
using QwkReader.Core.Text;

Console.OutputEncoding = Encoding.UTF8;

if (args.Length == 0)
{
    Console.WriteLine("""
        qwkdump <packet.qwk | folder> [options]
          (no options)        packet summary
          --list <conf>       list message headers in a conference
          --thread <conf>     show a conference as reply threads
          --show <conf> <num> print one message (plain text)
          --check             decode every body and color-parse it
          --rep-test <out>    write a sample .REP and read it back
        """);
    return 1;
}

var sw = Stopwatch.StartNew();
QwkPacket p;
try { p = QwkPacket.Load(args[0]); }
catch (Exception ex) { Console.Error.WriteLine($"error: {ex.Message}"); return 2; }
var loadMs = sw.ElapsedMilliseconds;

string opt = args.Length > 1 ? args[1] : "";
int Arg(int i) => args.Length > i && int.TryParse(args[i], out var v) ? v : throw new ArgumentException($"argument {i} must be a number");

switch (opt)
{
    case "":
        Summary();
        break;

    case "--list":
        foreach (var m in p.Messages.Where(m => m.Conference == Arg(2)))
            Console.WriteLine($"{m.Number,7} {m.Status} {m.Date:yyyy-MM-dd HH:mm}  {Trim(m.From, 22),-22} {Trim(m.To, 22),-22} {m.Subject}");
        break;

    case "--thread":
        foreach (var (m, d) in MessageThreader.Thread(p.Messages.Where(m => m.Conference == Arg(2)).ToList()))
            Console.WriteLine($"{m.Number,7} {new string(' ', d * 2)}{m.Subject}  ({m.From})");
        break;

    case "--show":
    {
        var m = p.Messages.FirstOrDefault(x => x.Conference == Arg(2) && x.Number == Arg(3));
        if (m == null) { Console.Error.WriteLine("no such message"); return 3; }
        var body = p.GetBody(m);
        Console.WriteLine($"From: {m.From}\nTo:   {m.To}\nSubj: {m.Subject}\nDate: {m.Date}  #{m.Number} ref {m.ReplyTo}  status '{m.Status}'");
        foreach (var k in body.Kludges) Console.WriteLine($"@{k.Key}: {k.Value}");
        Console.WriteLine(new string('-', 79));
        Console.WriteLine(ColorParser.StripCodes(body.Text));
        break;
    }

    case "--check":
    {
        sw.Restart();
        long chars = 0, spans = 0, kludges = 0;
        foreach (var m in p.Messages)
        {
            var b = p.GetBody(m);
            var s = ColorParser.Parse(b.Text);
            chars += b.Text.Length; spans += s.Count; kludges += b.Kludges.Count;
        }
        Console.WriteLine($"decoded {p.Messages.Count} bodies: {chars:N0} chars, {spans:N0} color spans, {kludges:N0} kludge lines in {sw.ElapsedMilliseconds} ms");
        break;
    }

    case "--taglines":
    {
        int found = 0;
        var distinct = new HashSet<string>(StringComparer.OrdinalIgnoreCase);
        foreach (var m in p.Messages)
        {
            var tag = TaglineExtractor.Find(ColorParser.StripCodes(p.GetBody(m).Text));
            if (tag == null) continue;
            found++;
            if (distinct.Add(tag) && distinct.Count <= (args.Length > 2 ? Arg(2) : 40)) Console.WriteLine($"  {tag}");
        }
        Console.WriteLine($"{found} of {p.Messages.Count} messages have a tagline; {distinct.Count} distinct");
        break;
    }

    case "--rep-test":
    {
        var outPath = args[2];
        var first = p.Messages.First(m => m.Conference != 0);
        var plain = ColorParser.StripCodes(p.GetBody(first).Text);
        var replies = new[]
        {
            new ReplyMessage { Conference = first.Conference, To = first.From, From = p.UserName,
                Subject = Quoter.ReSubject(first.Subject), ReplyTo = first.Number,
                Body = Quoter.Quote(first.From, first.To, plain) + "\nTest reply. Ünïcödé → CP437 ░▒▓\n" },
            new ReplyMessage { Conference = first.Conference, To = "A Very Long Recipient Name Over 25", From = p.UserName,
                Subject = "A subject line that is definitely longer than twenty-five", IsPrivate = true, Body = "Second." },
        };
        RepWriter.WriteRep(outPath, p.BbsId, replies, p.SupportsQwke);

        using var zip = ZipFile.OpenRead(outPath);
        var entry = zip.Entries.Single();
        using var ms = new MemoryStream();
        entry.Open().CopyTo(ms);
        var data = ms.ToArray();
        var warn = new List<string>();
        var back = MessageParser.Parse(data, isReply: true, warn);
        Console.WriteLine($"{outPath}: entry {entry.Name}, {data.Length} bytes, block0 '{Cp437.Decode(data.AsSpan(0, 16)).Trim()}'");
        foreach (var m in back)
        {
            var body = BodyParser.Parse(BodyText.Decode(data.AsSpan(m.BodyOffset, m.BodyLength)));
            Console.WriteLine($"  conf {m.Conference} '{m.Status}' to '{body.To ?? m.To}' subj '{body.Subject ?? m.Subject}' ref {m.ReplyTo} blocks {m.Blocks}");
            Console.WriteLine("  | " + body.Text.Replace("\n", "\n  | "));
        }
        foreach (var w in warn) Console.WriteLine("  warning: " + w);
        break;
    }

    default:
        Console.Error.WriteLine($"unknown option {opt}");
        return 1;
}
return 0;

void Summary()
{
    var c = p.Control;
    Console.WriteLine($"Packet   : {p.SourcePath}  (loaded in {loadMs} ms)");
    Console.WriteLine($"BBS      : {c.BbsName} [{p.BbsId}]  {c.City}  {c.Phone}");
    Console.WriteLine($"Sysop    : {c.Sysop}");
    Console.WriteLine($"User     : {c.UserName}{(p.ToReader?.Alias is { } a ? $"  (alias {a})" : "")}");
    Console.WriteLine($"Created  : {c.PacketDate}");
    if (p.Door is { } d) Console.WriteLine($"Door     : {d.Door} {d.Version}  control '{d.ControlName}'  types: {string.Join(',', d.ControlTypes)}");
    Console.WriteLine($"QWKE     : {(p.SupportsQwke ? "yes" : "no")}");
    Console.WriteLine($"Messages : {p.Messages.Count} (CONTROL.DAT says {c.TotalMessages})  in {p.Conferences.Count} conferences");
    Console.WriteLine($"Extras   : {string.Join(", ", p.TextFiles.Keys)}");
    foreach (var w in p.Warnings) Console.WriteLine($"WARNING  : {w}");
    Console.WriteLine();
    foreach (var g in p.Messages.GroupBy(m => m.Conference).OrderBy(g => g.Key))
        Console.WriteLine($"  {g.Key,5}  {Trim(p.ConferenceName(g.Key), 40),-40} {g.Count(),6}");
}

static string Trim(string s, int n) => s.Length <= n ? s : s[..(n - 1)] + "…";
