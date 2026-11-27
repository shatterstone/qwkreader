namespace QwkReader.Core.Replies;

public sealed class ReplyMessage
{
    public Guid Id { get; set; } = Guid.NewGuid();
    public int Conference { get; set; }
    public string To { get; set; } = "All";
    public string From { get; set; } = "";
    public string Subject { get; set; } = "";
    public bool IsPrivate { get; set; }
    /// <summary>Number of the message being replied to, or 0 for a new message.</summary>
    public int ReplyTo { get; set; }
    public DateTime Created { get; set; } = DateTime.Now;
    public string Body { get; set; } = "";
}
