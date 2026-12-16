// The shared palette handles selection, keyboard navigation and painting credits.
const strip = document.querySelector('.filmstrip');
const frames = [...strip.querySelectorAll('.lock-swatch')];
const compact = matchMedia('(max-width: 600px)');

function arrangeFrames() {
    const active = frames.findIndex(frame => frame.getAttribute('aria-checked') === 'true');
    const radius = compact.matches ? 1 : 2;
    frames.forEach((frame, index) => {
        const offset = (index - active + radius + frames.length) % frames.length - radius;
        frame.hidden = offset > radius;
        frame.style.order = offset;
    });
}

frames.forEach(frame => {
    const path = '/media/wallpapers/' + frame.dataset.id + '.jpg';
    frame.style.backgroundImage = 'url("' + path + '?v=' + window.VELLUM_MEDIA[path] + '")';
});
strip.querySelectorAll(':scope > button').forEach((arrow, index) => {
    arrow.addEventListener('click', () => {
        const current = frames.findIndex(frame => frame.getAttribute('aria-checked') === 'true');
        frames[(current + (index ? 1 : -1) + frames.length) % frames.length].click();
    });
});
document.addEventListener('vellum:theme', arrangeFrames);
compact.addEventListener('change', arrangeFrames);
arrangeFrames();
