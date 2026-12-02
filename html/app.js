// vanta-vehiclesales page: the sell page (at the sell point) and a car's contract (on the lot). Descriptions and
// names come from players, so everything is escaped; every button is a request the server checks.
(() => {
    const IN_GAME = typeof window.GetParentResourceName === 'function';
    const $ = (id) => document.getElementById(id);
    const esc = (t) => String(t ?? '').replace(/[&<>"']/g, (c) => ({ '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;', "'": '&#39;' }[c]));
    const num = (n) => (Number.isFinite(Number(n)) ? Number(n) : 0);
    const money = (n) => `$${num(n).toLocaleString('en-US')}`;
    const post = (name, data) => IN_GAME
        ? fetch(`https://${GetParentResourceName()}/${name}`, { method: 'POST', headers: { 'Content-Type': 'application/json' }, body: JSON.stringify(data || {}) }).then((r) => r.json()).catch(() => ({}))
        : Promise.resolve(window.SalesPreview(name, data || {}));

    let current = null;

    function message(text) {
        $('msg').textContent = text || '';
        $('msg').classList.toggle('is-hidden', !text);
    }

    const fact = (label, value, wide) => `<div class="fact ${wide ? 'fact--wide' : ''}"><small>${label}</small><strong>${value}</strong></div>`;

    function sell(d) {
        $('title').textContent = 'Sell your vehicle';
        const list = d.canList ? `
            <form class="form" id="sellForm" autocomplete="off">
                <div class="v-field"><label>Asking price (${money(d.min)} – ${money(d.max)})</label>
                    <input class="v-input" name="price" type="number" min="${num(d.min)}" max="${num(d.max)}" step="1" required></div>
                <div class="v-field"><label>Description</label>
                    <textarea class="v-input" name="description" maxlength="${num(d.maxDescription)}" placeholder="Condition, mods, anything a buyer should know"></textarea></div>
                <p class="form__hint">You get ${Math.round(num(d.share) * 100)}% of the price when it sells, even if you're away.</p>
                <button type="submit" class="v-btn v-btn--primary">Put it on the lot</button>
            </form>` : '<p class="note">This vehicle still has finance owing, so it can\'t be listed.</p>';
        const back = d.sellBack ? `<div class="actions"><button type="button" class="v-btn" data-act="sellBack">Sell to the lot for ${money(d.sellBack)}</button></div>` : '';
        $('body').innerHTML = `<div class="facts">${fact('Vehicle', esc(d.model))}${fact('Plate', esc(d.plate))}</div>${list}${back}`;
    }

    function contract(d) {
        $('title').textContent = d.model || 'Contract';
        const buttons = d.mine
            ? '<button type="button" class="v-btn v-btn--danger" data-act="takeBack">Take it back</button>'
            : '<button type="button" class="v-btn v-btn--primary" data-act="buy">Buy</button>';
        $('body').innerHTML = `
            <div class="facts">
                ${fact('Price', `<span class="price">${money(d.price)}</span>`, true)}
                ${fact('Seller', esc(d.seller) || '—')}
                ${fact('Plate', esc(d.plate))}
                <div class="fact fact--wide"><small>Description</small><p>${esc(d.description) || 'No description.'}</p></div>
            </div>
            <div class="actions">${buttons}</div>`;
    }

    function open(kind, d) {
        current = { kind, data: d };
        message('');
        $('business').textContent = d.business || 'Used car lot';
        if (kind === 'sell') sell(d); else contract(d);
        $('page').classList.remove('is-hidden');
    }

    function close() {
        $('page').classList.add('is-hidden');
        current = null;
    }

    async function act(action, extra) {
        message('');
        const res = await post('action', { action, ...extra });
        if (res && res.ok) close();
        else message('That didn\'t go through, see the notification.');
    }

    $('body').addEventListener('click', (e) => {
        const b = e.target.closest('[data-act]');
        if (!b || !current) return;
        act(b.dataset.act, { id: current.data.id });
    });
    $('body').addEventListener('submit', (e) => {
        if (e.target.id !== 'sellForm') return;
        e.preventDefault();
        const f = e.target.elements;
        act('list', { price: Math.floor(num(f.price.value)), description: f.description.value.slice(0, 500) });
    });
    document.querySelector('[data-close]').addEventListener('click', () => { close(); post('close'); });
    window.addEventListener('keydown', (e) => { if (e.key === 'Escape' && current) { close(); post('close'); } });

    window.addEventListener('message', (e) => {
        const m = e.data || {};
        if ((m.action === 'sell' || m.action === 'contract') && m.data) open(m.action, m.data);
        else if (m.action === 'close') close();
    });

    if (IN_GAME) {
        post('vantaAccent').then((d) => { if (d && /^#[0-9a-f]{3,8}$/i.test(d.accent || '')) document.documentElement.style.setProperty('--v-accent', d.accent); });
    }

    // ── browser preview: sample data (?sell for the sell page) ────────────────
    if (!IN_GAME) {
        document.body.style.background = 'linear-gradient(180deg, #4b5563, #1f2937)';
        window.SalesPreview = (name) => (name === 'action' ? { ok: false } : {});
        if (location.search === '?sell') {
            window.postMessage({ action: 'sell', data: { business: "Larry's Vehicle Sales", plate: '8AB 123', model: 'Dinka Blista', min: 500, max: 39000, share: 0.77, canList: true, sellBack: 6500, maxDescription: 300 } }, '*');
        } else {
            window.postMessage({ action: 'contract', data: { id: 4, business: "Larry's Vehicle Sales", model: 'Pegassi Zentorno', plate: '4XY 991', price: 512000, seller: 'Sam <b>Cruz</b>', description: 'Full engine upgrades, new tyres.\nNever crashed.', mine: false } }, '*');
        }
    }
})();
