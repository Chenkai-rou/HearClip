namespace HearClip.Core;

public readonly record struct Chord(int Mods, int Key)
{
    public bool Valid => (Mods & ~7) == 0 &&
        ((Mods == 0 && Key is 49 or 50) ||
         ((Mods & 3) != 0 && (Key is >= 48 and <= 57 or >= 65 and <= 90 or >= 112 and <= 122)));
    public override string ToString() => ((Mods & 2) != 0 ? "Ctrl + " : "") +
        ((Mods & 1) != 0 ? "Alt + " : "") + ((Mods & 4) != 0 ? "Shift + " : "") +
        (Key >= 112 ? $"F{Key - 111}" : ((char)Key).ToString());
}
public record Pair(Chord Start, Chord Stop)
{
    public static Pair Default => new(new(0, 49), new(0, 50));
    public bool Valid => Start.Valid && Stop.Valid && Start != Stop;
}

public sealed class Shortcuts(Func<int, Chord, bool> register, Action<int> release)
{
    public Pair Keys { get; private set; } = Pair.Default;
    public bool Enabled { get; private set; }
    public string? Warning { get; private set; }
    private Chord? Bind(Pair keys)
    {
        if (!register(1, keys.Start)) return keys.Start;
        if (register(2, keys.Stop)) { Enabled = true; return null; }
        release(1);
        return keys.Stop;
    }
    public void Disable()
    {
        if (Enabled) { release(1); release(2); }
        Enabled = false;
    }
    public bool Change(Pair candidate, bool enabled)
    {
        if (!candidate.Valid)
        {
            Warning = candidate.Start == candidate.Stop ? "开始和结束不能使用同一个快捷键。" :
                "可用单独的 1 / 2，或 Ctrl、Alt 加字母、数字、F1–F11。";
            return false;
        }
        bool restore = Enabled;
        Disable();
        if (enabled && Bind(candidate) is Chord failed)
        {
            if (restore) Bind(Keys);
            Warning = $"{failed} 注册失败，可能已被占用。" +
                (Enabled ? "原快捷键仍有效。" : "全局快捷键已关闭。");
            return false;
        }
        Warning = null;
        Keys = candidate;
        return true;
    }
}
