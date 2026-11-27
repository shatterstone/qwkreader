namespace QwkReader.Core.Packets;

public static class MessageThreader
{
    /// <summary>
    /// Orders messages into reply threads (depth-first), using HEADERS.DAT Message-IDs when
    /// present and the QWK reply-to number otherwise. Packet order is kept within each level.
    /// </summary>
    public static List<(QwkMessage Message, int Depth)> Thread(IReadOnlyList<QwkMessage> messages)
    {
        var byNumber = new Dictionary<int, QwkMessage>();
        var byId = new Dictionary<string, QwkMessage>(StringComparer.Ordinal);
        foreach (var m in messages)
        {
            byNumber.TryAdd(m.Number, m);
            if (m.MessageId is { Length: > 0 } id) byId.TryAdd(id, m);
        }

        var children = new Dictionary<QwkMessage, List<QwkMessage>>(ReferenceEqualityComparer.Instance);
        var roots = new List<QwkMessage>();
        foreach (var m in messages)
        {
            QwkMessage? parent = null;
            if (m.InReplyTo is { Length: > 0 } irt && byId.TryGetValue(irt, out var p1)) parent = p1;
            else if (m.ReplyTo > 0 && byNumber.TryGetValue(m.ReplyTo, out var p2)) parent = p2;

            if (parent == null || ReferenceEquals(parent, m)) roots.Add(m);
            else
            {
                if (!children.TryGetValue(parent, out var list)) children[parent] = list = new();
                list.Add(m);
            }
        }

        var result = new List<(QwkMessage, int)>(messages.Count);
        var seen = new HashSet<QwkMessage>(ReferenceEqualityComparer.Instance);

        void Walk(QwkMessage m, int depth)
        {
            if (!seen.Add(m)) return;
            result.Add((m, depth));
            if (children.TryGetValue(m, out var kids))
                foreach (var k in kids) Walk(k, Math.Min(depth + 1, 30));
        }

        foreach (var r in roots) Walk(r, 0);
        foreach (var m in messages) if (!seen.Contains(m)) Walk(m, 0); // reply cycles
        return result;
    }
}
