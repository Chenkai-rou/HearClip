using System;
using System.IO;
using System.Text.Json;
using HearClip.Core;

namespace HearClip;
internal sealed record Preferences(bool English, bool KeysEnabled, Pair Keys, string? Endpoint)
{
    static readonly string Root = Path.Combine(Environment.GetFolderPath(
        Environment.SpecialFolder.LocalApplicationData), "HearClip");
    static readonly string FilePath = Path.Combine(Root, "settings.json");
    public static Preferences Load()
    {
        try
        {
            var value = JsonSerializer.Deserialize<Preferences>(File.ReadAllBytes(FilePath));
            if (value?.Keys?.Valid == true) return value;
        }
        catch (Exception e) when (e is IOException or JsonException or UnauthorizedAccessException) { }
        return new(false, true, Pair.Default, null);
    }
    public bool Save()
    {
        try
        {
            Directory.CreateDirectory(Root);
            File.WriteAllBytes(FilePath + ".new", JsonSerializer.SerializeToUtf8Bytes(this));
            File.Move(FilePath + ".new", FilePath, true);
            return true;
        }
        catch (Exception e) when (e is IOException or UnauthorizedAccessException) { return false; }
    }
}
