.pragma library

// OpenMono Nerd ikonok egyszer kiszamolt magassag-aranyai (glyph -> fit).
// Igy nem minden IconGlyph peldany hoz letre sajat 100 px-es TextMetrics-et.
var _fits = Object.create(null);

function get(text) {
    return _fits[text];
}

function set(text, ratio) {
    _fits[text] = ratio;
}
