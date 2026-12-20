.pragma library

// Folyamatszintu gyorsitotar a launcher ikon-indexehez es frecency-adataihoz.
// Igy a LauncherPopup bezaras utan gond nelkul lebontja a PanelWindow-t, az
// ujboli megnyitasnal viszont nem kell ujra `find -L` / `awk` folyamatot inditani.
var fileIndex = null;
var iconCache = {};
var iconCacheKeys = [];
var frecencyStats = null;
