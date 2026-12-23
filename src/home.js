// The front page: a small working model of the shell, the theme cards and a few
// small things. The theme itself is theme.js; menus, tabs and videos are site.js.
(function () {
    'use strict';

    var V = window.Vellum;
    if (!V) return;

    var calm = window.matchMedia('(prefers-reduced-motion: reduce)').matches;
    function $(selector, scope) { return (scope || document).querySelector(selector); }
    function $$(selector, scope) { return Array.prototype.slice.call((scope || document).querySelectorAll(selector)); }
    function el(tag, className, text) {
        var node = document.createElement(tag);
        if (className) node.className = className;
        if (text !== undefined) node.textContent = text;
        return node;
    }
    function two(number) { return (number < 10 ? '0' : '') + number; }

    var screen = $('.screen');
    var themes = V.themes;

    // -- Theme cards ------------------------------------------------------------

    function initThemes() {
        var group = $('.swatches');
        if (!group) return;
        var cards = themes.map(function (theme) {
            var c = theme.colors;
            var card = el('button', 'swatch');
            card.type = 'button';
            card.setAttribute('role', 'radio');
            card.style.background = c.bg;
            card.style.color = c.fg;
            card.appendChild(el('span', '', theme.dynamic ? 'Dynamic' : theme.name));
            var strip = el('i');
            strip.setAttribute('aria-hidden', 'true');
            strip.style.background = 'linear-gradient(90deg, ' + [c.accent, c.yellow, c.green, c.blue, c.magenta].map(function (colour, index) {
                return colour + ' ' + index * 20 + '% ' + (index + 1) * 20 + '%';
            }).join(', ') + ')';
            card.appendChild(strip);
            card.addEventListener('click', function () { V.commit(theme.id); });
            group.appendChild(card);
            return card;
        });
        function check() {
            cards.forEach(function (card, index) {
                var on = themes[index].id === V.applied.id;
                card.setAttribute('aria-checked', on ? 'true' : 'false');
                card.tabIndex = on ? 0 : -1;
            });
            $$('[data-applied]').forEach(function (node) { node.textContent = V.applied.name; });
        }
        group.addEventListener('keydown', function (event) {
            var step = { ArrowRight: 1, ArrowDown: 1, ArrowLeft: -1, ArrowUp: -1 }[event.key];
            if (!step) return;
            event.preventDefault();
            var next = (cards.indexOf(document.activeElement) + step + cards.length) % cards.length;
            V.commit(themes[next].id);
            cards[next].focus();
        });
        document.addEventListener('vellum:theme', check);
        check();
    }

    // -- Clock ---------------------------------------------------------------------

    function initClock() {
        var nodes = $$('[data-clock]');
        if (!nodes.length) return;
        function tick() {
            var now = new Date();
            var time = two(now.getHours()) + ':' + two(now.getMinutes());
            var day = now.toLocaleDateString('en-US', { weekday: 'long' });
            var texts = { bar: day + ' ' + time, day: day, time: time, date: now.toLocaleDateString('en-US', { month: 'long', day: 'numeric', year: 'numeric' }) };
            nodes.forEach(function (node) {
                var text = texts[node.dataset.clock];
                if (node.textContent !== text) node.textContent = text;
            });
        }
        tick();
        setInterval(tick, 1000);
    }

    // -- Panels: one at a time, as in the shell --------------------------------------

    var opened = 'dashboard';
    function open(name, quiet) {
        opened = name;
        $$('.pop, .away', screen).forEach(function (panel) { panel.hidden = panel.id !== 'pop-' + name; });
        $$('[data-open]', screen).forEach(function (button) {
            button.setAttribute('aria-expanded', button.dataset.open === name ? 'true' : 'false');
        });
        screen.classList.toggle('locked', name === 'lock');
        $('.toast', screen).hidden = true;
        if (quiet) return;
        var field = name && $('#pop-' + name + ' input[type="text"]');
        if (field) {
            field.value = '';
            field.dispatchEvent(new Event('input'));
            // On a phone this would raise the keyboard over the demo.
            if (window.matchMedia('(hover: hover)').matches) field.focus({ preventScroll: true });
        }
    }
    function say(text) {
        var toast = $('.toast', screen);
        toast.textContent = text;
        toast.hidden = false;
        clearTimeout(say.timer);
        say.timer = setTimeout(function () { toast.hidden = true; }, 3200);
    }

    function initPanels() {
        $$('[data-open]', screen).forEach(function (button) {
            button.setAttribute('aria-controls', 'pop-' + button.dataset.open);
            button.addEventListener('click', function () {
                open(opened === button.dataset.open ? '' : button.dataset.open);
            });
        });
        // The letters work while the focus is in the demo, without Super.
        screen.addEventListener('keydown', function (event) {
            if (event.key === 'Escape' && opened) {
                var from = $('.keys [data-open="' + opened + '"]', screen);
                open('');
                from.focus({ preventScroll: true });
                return;
            }
            if (event.target.tagName === 'INPUT' || event.ctrlKey || event.metaKey || event.altKey || opened === 'lock') return;
            if (event.key === ' ') return;  // Space presses the focused button
            var button = $('.keys [data-key="' + (/^[a-z]$/i.test(event.key) ? event.key.toLowerCase() : '-') + '"]', screen);
            if (button) { event.preventDefault(); button.click(); }
        });
        // A click on the empty desktop closes the panel.
        screen.addEventListener('click', function (event) { if (event.target === screen && opened !== 'lock') open(''); });

        var spaces = $$('.spaces button', screen);
        spaces.forEach(function (space) {
            space.addEventListener('click', function () {
                spaces.forEach(function (other) { other.setAttribute('aria-pressed', other === space ? 'true' : 'false'); });
                open('');
            });
        });
        $('.away-field', screen).addEventListener('submit', function (event) {
            event.preventDefault();
            open('dashboard');
            $('.keys [data-open="lock"]', screen).focus({ preventScroll: true });
        });
        open('dashboard', true);
    }

    // A list under a search field: arrows move, Enter runs, clicking works too.
    function searchList(input, holder, count, find, run) {
        var rows = [], items = [], at = 0;
        function mark(next) {
            if (!rows.length) return;
            at = (next + rows.length) % rows.length;
            rows.forEach(function (row, index) { row.classList.toggle('on', index === at); });
        }
        function draw() {
            items = find(input.value.trim());
            holder.textContent = '';
            rows = items.map(function (item, index) {
                var row = el('button', 'row');
                row.type = 'button';
                row.tabIndex = -1;
                row.appendChild(el('span', 'tile', item.icon || item.name.charAt(0)));
                var text = el('span', '', item.name);
                text.appendChild(el('small', '', item.note));
                row.appendChild(text);
                row.addEventListener('mousemove', function () { if (at !== index) mark(index); });
                row.addEventListener('click', function () { run(item); });
                holder.appendChild(row);
                return row;
            });
            if (!rows.length) holder.appendChild(el('p', 'empty', 'Nothing matches “' + input.value.trim() + '”.'));
            count.textContent = items.length + (items.length === 1 ? ' result' : ' results');
            mark(0);
        }
        input.addEventListener('input', draw);
        input.addEventListener('keydown', function (event) {
            if (event.key === 'ArrowDown') { event.preventDefault(); mark(at + 1); }
            else if (event.key === 'ArrowUp') { event.preventDefault(); mark(at - 1); }
            else if (event.key === 'Enter' && items[at]) { event.preventDefault(); run(items[at]); }
        });
        draw();
        return draw;
    }

    // + - * / and brackets, read by hand: nothing typed here is ever run as code.
    function sum(text) {
        if (!/^[\d\s.+\-*\/()]+$/.test(text) || !/\d\s*[+\-*\/]/.test(text)) return null;
        var parts = text.match(/\d+\.?\d*|\.\d+|[+\-*\/()]/g), at = 0;
        function atom() {
            var part = parts[at++];
            if (part === '-') return -atom();
            if (part === '(') { var inside = add(); if (parts[at++] !== ')') throw 0; return inside; }
            if (!/\d/.test(part || '')) throw 0;
            return parseFloat(part);
        }
        function times() { var v = atom(); while (parts[at] === '*' || parts[at] === '/') v = parts[at++] === '*' ? v * atom() : v / atom(); return v; }
        function add() { var v = times(); while (parts[at] === '+' || parts[at] === '-') v = parts[at++] === '+' ? v + times() : v - times(); return v; }
        try {
            var value = add();
            return at === parts.length && isFinite(value) ? String(Math.round(value * 1e8) / 1e8) : null;
        } catch (e) { return null; }
    }

    function initLauncher() {
        var app = function (name, note) { return { name: name, note: note, says: name + ' would open here.' }; };
        var emoji = function (icon, name) { return { icon: icon, name: name, note: 'Copy emoji', says: icon + ' would be on your clipboard.' }; };
        var action = function (name, note, panel) { return { name: name, note: note, panel: panel }; };
        var all = [
            app('Firefox', 'Web browser'), app('Files', 'File manager'), app('kitty', 'Terminal'), app('Neovim', 'Text editor'),
            app('Hibiki', 'Music player'), app('Firewall', 'Firewall configuration'), app('Settings', 'Vellum settings'), app('btop', 'System monitor'),
            action('Lock', 'Lock the screen', 'lock'), action('Dashboard', 'Music, weather and calendar', 'dashboard'),
            action('Sound', 'Outputs and volume', 'audio'), action('Notifications', 'What you missed', 'notifications'), action('Clipboard', 'What you copied', 'clipboard'),
            emoji('🔥', 'fire'), emoji('🎉', 'party'), emoji('🌙', 'moon'), emoji('☕', 'coffee'), emoji('🐧', 'penguin'), emoji('🎨', 'palette'),
            emoji('❤️', 'heart'), emoji('🚀', 'rocket'), emoji('🌊', 'wave'), emoji('⭐', 'star')
        ];
        searchList($('[data-launcher-input]'), $('[data-launcher-rows]'), $('[data-launcher-count]'), function (query) {
            var value = sum(query);
            if (value !== null) return [{ icon: '=', name: value, note: query, says: value + ' would be on your clipboard.' }];
            var q = query.toLowerCase();
            var starts = all.filter(function (item) { return item.name.toLowerCase().indexOf(q) === 0; });
            var has = all.filter(function (item) { return starts.indexOf(item) < 0 && (item.name + ' ' + item.note).toLowerCase().indexOf(q) >= 0; });
            return starts.concat(q ? has : []).slice(0, 5);
        }, function (item) {
            open(item.panel || '');
            if (item.says) say(item.says);
        });
    }

    function initClipboard() {
        var items = [
            { icon: '¶', name: 'Meeting moved to Thursday, 14:00 in Studio 3.', note: 'Text, just now' },
            { icon: '#', name: '#d8a657', note: 'Text, 2 minutes ago' },
            { icon: '▣', name: 'Screenshot', note: 'Image, 1600 × 900' },
            { icon: '¶', name: 'https://vellum.asked.hu/guide/installation.html', note: 'Text, 10 minutes ago' },
            { icon: '¶', name: './install.sh --demo', note: 'Text, an hour ago' }
        ];
        searchList($('[data-clip-input]'), $('[data-clip-rows]'), $('[data-clip-count]'), function (query) {
            return items.filter(function (item) { return (item.name + ' ' + item.note).toLowerCase().indexOf(query.toLowerCase()) >= 0; });
        }, function (item) {
            open('');
            say('“' + (item.name.length > 28 ? item.name.slice(0, 27) + '…' : item.name) + '” would be pasted here.');
        });
    }

    function initNotifications() {
        var list = $('[data-notes]'), empty = $('[data-notes-empty]');
        function update() { empty.hidden = !!list.children.length; $('[data-clear-all]').hidden = !list.children.length; }
        list.addEventListener('click', function (event) {
            var button = event.target.closest('[data-clear]');
            if (!button) return;
            button.closest('li').remove();
            update();
            ($('[data-clear]', list) || $('[data-silence]')).focus({ preventScroll: true });
        });
        $('[data-clear-all]').addEventListener('click', function () {
            list.textContent = '';
            update();
            $('[data-silence]').focus({ preventScroll: true });
        });
        $('[data-silence]').addEventListener('click', function () {
            var on = this.getAttribute('aria-pressed') !== 'true';
            this.setAttribute('aria-pressed', on ? 'true' : 'false');
            $('[data-bell]').setAttribute('href', on ? '#i-bell-off' : '#i-bell');
        });
    }

    // -- Music, sound and the meters ---------------------------------------------------

    var playing = true, volume = 62;
    function initSound() {
        $('[data-master]').addEventListener('input', function () {
            volume = +this.value;
            this.parentNode.style.setProperty('--at', volume + '%');
            $$('[data-volume]').forEach(function (node) { node.textContent = volume + '%'; });
            if (calm) paint();
        });
        $$('.stream input').forEach(function (range) {
            range.addEventListener('input', function () {
                range.style.setProperty('--at', range.value + '%');
                range.nextElementSibling.textContent = range.value + '%';
            });
        });

        var length = 167, elapsed = 56;
        var tracks = ['Slow Water', 'Paper Lantern', 'North Window'], track = 0;
        function place() {
            $('[data-elapsed]').textContent = Math.floor(elapsed / 60) + ':' + two(Math.floor(elapsed % 60));
            $('[data-progress]').style.width = elapsed / length * 100 + '%';
        }
        var play = $('[data-play]');
        play.addEventListener('click', function () {
            playing = !playing;
            play.setAttribute('aria-label', playing ? 'Pause' : 'Play');
            $('use', play).setAttribute('href', playing ? '#i-pause' : '#i-play');
            screen.classList.toggle('paused', !playing);
            paint();
        });
        $$('[data-skip]').forEach(function (button, index) {
            button.addEventListener('click', function () {
                track = (track + (index ? 1 : tracks.length - 1)) % tracks.length;
                $('.player-title').textContent = tracks[track];
                elapsed = 0;
                place();
            });
        });
        setInterval(function () {
            if (!playing || !visible || document.hidden) return;
            elapsed = (elapsed + 1) % length;
            place();
        }, 1000);

        // The processor graph walks one step a second.
        var load = [8, 5, 9, 6, 22, 7, 30, 12, 5, 40, 34, 9, 6, 18, 7, 26, 5, 8, 14, 5];
        function graph() {
            $('[data-cpu]').textContent = load[load.length - 1] + '%';
            $('[data-cpu-line]').setAttribute('points', load.map(function (value, index) {
                return (index / (load.length - 1) * 160).toFixed(1) + ',' + (57 - value * 1.2).toFixed(1);
            }).join(' '));
        }
        graph();
        if (!calm) setInterval(function () {
            if (!visible || document.hidden || opened !== 'dashboard') return;
            load.shift();
            load.push(Math.round(4 + Math.pow(Math.random(), 3) * 40));
            graph();
        }, 1000);
    }

    var visible = true;
    var waves = $$('[data-wave]');
    function paint() {
        var time = calm ? 2 : performance.now() / 1000;
        var colour = getComputedStyle(document.documentElement).getPropertyValue('--accent');
        waves.forEach(function (canvas) {
            var width = canvas.clientWidth, height = canvas.clientHeight;
            if (!width) return;
            var ratio = Math.min(2, window.devicePixelRatio || 1);
            if (canvas.width !== Math.round(width * ratio)) { canvas.width = Math.round(width * ratio); canvas.height = Math.round(height * ratio); }
            var pen = canvas.getContext('2d');
            pen.setTransform(ratio, 0, 0, ratio, 0, 0);
            pen.clearRect(0, 0, width, height);
            pen.fillStyle = colour;
            var centred = canvas.dataset.wave === 'player';
            for (var x = 0, i = 0; x < width - 3; x += 6, i++) {
                var level = !playing ? 0.12 : 0.2 + 0.8 * Math.pow(Math.abs(Math.sin(i * 0.31 + time * 1.7) * Math.sin(i * 0.13 - time * 0.9) * Math.cos(i * 0.053 + time * 0.6)), 0.8);
                var tall = Math.max(3, level * height * (centred ? 1 : 0.7));
                pen.fillRect(x, centred ? (height - tall) / 2 : height - tall, 3, tall);
            }
        });
    }
    function initWaves() {
        document.addEventListener('vellum:theme', paint);
        window.addEventListener('resize', paint);
        if ('IntersectionObserver' in window) new IntersectionObserver(function (entries) { visible = entries[0].isIntersecting; }).observe(screen);
        paint();
        if (calm) { $$('[data-open]', screen).forEach(function (button) { button.addEventListener('click', paint); }); return; }
        var last = 0;
        (function frame(now) {
            if (visible && playing && now - last > 40) { last = now; paint(); }
            else if (!playing && (opened === 'audio' || opened === 'dashboard') && now - last > 250) { last = now; paint(); }
            requestAnimationFrame(frame);
        })(0);
    }

    function initCalendar() {
        var grid = $('[data-calendar]'), title = $('[data-month]');
        var today = new Date(), shown = new Date(today.getFullYear(), today.getMonth(), 1);
        function draw() {
            title.textContent = shown.toLocaleDateString('en-US', { month: 'long', year: 'numeric' });
            grid.textContent = '';
            ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'].forEach(function (day) { grid.appendChild(el('small', '', day)); });
            var days = new Date(shown.getFullYear(), shown.getMonth() + 1, 0).getDate();
            for (var day = 1; day <= days; day++) {
                var cell = el('span', '', day);
                if (day === 1) cell.style.gridColumnStart = (shown.getDay() + 6) % 7 + 1;
                if (day === today.getDate() && shown.getMonth() === today.getMonth() && shown.getFullYear() === today.getFullYear()) cell.className = 'today';
                grid.appendChild(cell);
            }
        }
        $$('[data-month-step]').forEach(function (button) {
            button.addEventListener('click', function () { shown.setMonth(shown.getMonth() + +button.dataset.monthStep); draw(); });
        });
        draw();
    }

    // -- Small things -------------------------------------------------------------------

    function initSeason() {
        var today = new Date();
        var day = two(today.getMonth() + 1) + '-' + two(today.getDate());
        $$('.monitor[data-from]').forEach(function (monitor) {
            var from = monitor.dataset.from, to = monitor.dataset.to;
            var on = from <= to ? day >= from && day <= to : day >= from || day <= to;
            if (on) $('figcaption', monitor).appendChild(el('span', 'monitor-now', 'In season now'));
        });
    }

    function initCommand() {
        var button = $('.command-copy');
        if (!button || !navigator.clipboard) return;
        button.addEventListener('click', function () {
            navigator.clipboard.writeText($('.command code').textContent).then(function () {
                button.textContent = 'Copied';
                setTimeout(function () { button.textContent = 'Copy command'; }, 1800);
            }, function () {});
        });
    }

    function initLost() {
        var lost = $('[data-lost]');
        if (lost) lost.textContent = decodeURI(window.location.pathname).slice(0, 60);
    }

    initThemes();
    initClock();
    if (screen && $('.keys', screen)) {
        initPanels();
        initLauncher();
        initClipboard();
        initNotifications();
        initSound();
        initCalendar();
        initWaves();
    }
    initSeason();
    initCommand();
    initLost();
})();
