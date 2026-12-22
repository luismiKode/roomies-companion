// SPDX-License-Identifier: GPL-3.0-or-later
// Which language a chat is in, so that its character speaks it too. Spanish or English, from the most common words; nothing leaves the PC.
using System.Globalization;
using System.Text.RegularExpressions;

namespace Roomies;

internal enum Lang { Es, En }

internal static partial class Language
{
    private static readonly HashSet<string> Es = [.. "el la los las un una unos unas de del al y o que qué en es son está están por para con sin se lo le les me te mi tu su sus no sí ya pero como cómo más muy esto esta este eso esa ese hay ha han he ver mira mirar hacer haz pon quiero porque cuando cuándo donde dónde todo todos toda también ahora luego sobre entre hasta desde otra otro nada algo cada versión".Split(' ')];
    private static readonly HashSet<string> En = [.. "the a an of and or to in is are was were be been for with without on at by from this that these those it its i you we they he she my your our not no yes but how what why when where which who all also now then about into have has had do does did can could should would will please make run check fix add new current state tests".Split(' ')];

    public static Lang OfPc => CultureInfo.CurrentUICulture.TwoLetterISOLanguageName == "es" ? Lang.Es : Lang.En;

    /// <summary>The language of a text with enough to read; null if it isn't clear.</summary>
    public static Lang? Of(string t) => t.Length < 20 ? null : Sure(t, 2);

    /// <summary>Would this text be out of place in a chat in this language?</summary>
    public static bool Clashes(Lang l, string t) => t.Split(' ', StringSplitOptions.RemoveEmptyEntries).Length >= 2 && Sure(t, 1) is { } o && o != l;

    private static Lang? Sure(string t, int min)
    {
        int es = 0, en = 0;
        foreach (Match m in Word().Matches(t.ToLowerInvariant()))
        {
            if (Es.Contains(m.Value)) es++;
            if (En.Contains(m.Value)) en++;
        }
        es += t.IndexOfAny(['ñ', '¿', '¡', 'á', 'é', 'í', 'ó', 'ú']) >= 0 ? 1 : 0;
        return es >= min && es > en * 1.5 ? Lang.Es : en >= min && en > es * 1.5 ? Lang.En : null;
    }

    [GeneratedRegex(@"\p{L}+")] private static partial Regex Word();
}

/// <summary>The same thing in both languages. What Claude wrote is the same in both.</summary>
internal readonly record struct Say(string Es, string En)
{
    public static readonly Say Nothing = new("", "");
    public static Say Own(string? t) => new(t ?? "", t ?? "");
    /// <summary>Empty if it's Claude's and it's in the other language.</summary>
    public string In(Lang l) => Es == En ? (Language.Clashes(l, Es) ? "" : Es) : l == Lang.Es ? Es : En;
}
