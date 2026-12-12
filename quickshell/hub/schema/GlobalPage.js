.pragma library

// Global: the cross-cutting preferences that are not tied to one surface --
// interface language, regional formats (dates/numbers/currency), the machine
// location (weather + clock), the shell text size, and the blur and dim the
// desktop takes behind open windows. Every key is a plain shell.json value (src
// "shell"), so the daemon persists and the shell retunes live. These were
// collected here from Desktop (weather, the window blur) and from nowhere at all
// (language, text size were config-only, with no editor), so each key lives in
// exactly one page -- no overlap.
var rows = [
    {
        "tab": "Region & fonts",
        "group": "LANGUAGE & REGION",
        "key": "language",
        "label": "Language",
        "desc": "Interface language; Auto follows your system locale.",
        "ctl": "pick",
        "src": "shell",
        // the list is not written here: `set` points the picker at the one
        // language table (omarchy/i18n/langs.json, via I18n), so adding a
        // language never means editing this file.
        "set": "languages"
    }, {
        "tab": "Region & fonts",
        "group": "LANGUAGE & REGION",
        "key": "formatLocale",
        "label": "Regional formats",
        "desc": "Dates, numbers and month names use this region.",
        "ctl": "pick",
        "src": "shell",
        "set": "locales"
    }, {
        "tab": "Region & fonts",
        "group": "LANGUAGE & REGION",
        "key": "general.clock_format_24_h",
        "label": "24-hour time",
        "desc": "Use 24-hour time everywhere in OmarchySettings. Turn off for 12-hour time with AM/PM.",
        "ctl": "sw",
        "src": "shell"
    }, {
        "tab": "Region & fonts",
        "group": "LOCATION",
        "key": "timezone",
        "label": "Time zone",
        "desc": "The system clock's time zone; applied live.",
        "ctl": "timezone"
    }, {
        "tab": "Region & fonts",
        "group": "INTERFACE",
        "key": "showJapaneseGloss",
        "label": "Japanese glosses",
        "desc": "Show OmarchySettings's Japanese glosses, decorative text and mark across the desktop. Off keeps English and Latin marks; CJK fonts, language support and your content are unaffected.",
        "ctl": "sw",
        "src": "shell"
    }, {
        "tab": "Region & fonts",
        "group": "FONT",
        "key": "terminalFontFamily",
        "label": "Terminal font",
        "desc": "The monospace face used by terminals and code. Omarchy writes the pick into fontconfig and every terminal config, so it lands everywhere at once.",
        "ctl": "pick",
        "src": "shell",
        "opts": []
    }, {
        // Omarchy has one text-size knob, in pixels: it drives the shell base
        // size, the GTK scale factor and the terminal point size together. The
        // ported schema exposed that single knob twice (points, and an
        // "interface scale" percentage) plus a proportional face Omarchy ships
        // with the theme and cannot set, so this page offers the real one.
        "tab": "Region & fonts",
        "group": "FONT",
        "key": "fontSize",
        "label": "Font size",
        "desc": "Omarchy's text size, in pixels: the shell, apps and terminals scale together.",
        "ctl": "step",
        "src": "shell",
        "lo": 9,
        "hi": 20,
        "unit": " px"
    }
];
