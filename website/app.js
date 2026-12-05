const state = {
    products: [],
    source: 'demo',
    status: null,
    cart: new Map(),
    selectedOffers: new Map(),
    offerSort: 'recommended',
    currency: 'INR',
    requestId: null,
    customerProfile: null,
    caseFlow: null,
    adminPartners: [],
    partnerOfferRecords: []
};

const $ = selector => document.querySelector(selector);
const html = value => String(value ?? '').replace(/[&<>"']/g, char => ({ '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;', "'": '&#39;' })[char]);
const money = value => new Intl.NumberFormat('en-IN', { style: 'currency', currency: state.currency, maximumFractionDigits: 2 }).format(Number(value) || 0);
const GUEST_CART_KEY = 'field-form-cart:guest';
const VISITOR_ID_KEY = 'field-form-analytics:visitor';
const VISIT_SESSION_KEY = 'field-form-analytics:session';
let customerCartSaveTimer = null;

async function api(path, options = {}) {
    let response;
    try {
        response = await fetch(path, {
            ...options,
            headers: { ...(options.body ? { 'Content-Type': 'application/json' } : {}), ...(options.headers || {}) }
        });
    } catch (error) {
        if (error instanceof TypeError) {
            throw new Error(`Could not reach the storefront server at ${location.origin}. Open the store from its running Node server (normally http://localhost:4173) and try again.`);
        }
        throw error;
    }
    const raw = await response.text();
    let data = {};
    if (raw) {
        try { data = JSON.parse(raw); } catch { data = { error: raw.slice(0, 240) }; }
    }
    if (!response.ok) throw new Error(data.error || `Request failed (${response.status}).`);
    return data;
}

function getAnalyticsVisitorId() {
    let visitorId = localStorage.getItem(VISITOR_ID_KEY);
    if (!visitorId) {
        visitorId = crypto.randomUUID();
        localStorage.setItem(VISITOR_ID_KEY, visitorId);
    }
    return visitorId;
}

function getAnalyticsSessionId() {
    const now = Date.now();
    let session;
    try { session = JSON.parse(localStorage.getItem(VISIT_SESSION_KEY) || 'null'); } catch { session = null; }
    if (!session?.id || now - Number(session.lastSeen || 0) > 30 * 60 * 1000) {
        session = { id: crypto.randomUUID(), lastSeen: now };
    } else {
        session.lastSeen = now;
    }
    localStorage.setItem(VISIT_SESSION_KEY, JSON.stringify(session));
    return session.id;
}

function recordPageView() {
    api('/api/analytics/page-view', {
        method: 'POST',
        body: JSON.stringify({
            visitorId: getAnalyticsVisitorId(),
            sessionId: getAnalyticsSessionId(),
            pageViewId: crypto.randomUUID(),
            path: `${location.pathname}${location.hash}`
        })
    }).catch(() => {});
}

function setError(element, message = '') {
    element.textContent = message;
    element.classList.toggle('hidden', !message);
}

function toast(message) {
    const element = $('#toast');
    element.textContent = message;
    element.classList.add('is-visible');
    clearTimeout(toast.timer);
    toast.timer = setTimeout(() => element.classList.remove('is-visible'), 3200);
}

function productArtClass(product, index) {
    const value = `${product.Product_Code__c || ''}${product.Name || ''}`;
    let hash = index;
    for (const char of value) hash = (hash * 31 + char.charCodeAt(0)) >>> 0;
    return `product-art tone-${hash % 5}`;
}

function renderCategories() {
    const categories = ['All items', ...new Set(state.products.map(product => product.Category__c).filter(Boolean))];
    const root = $('#categoryFilters');
    root.innerHTML = categories.map((category, index) => `<button class="category-chip${index === 0 ? ' is-active' : ''}" type="button" data-category="${html(category)}">${html(category)}</button>`).join('');
    root.dataset.active = 'All items';
}

function renderQuickCategories() {
    const root = $('#quickCategoryGrid');
    const groups = [...new Set(state.products.map(product => product.Category__c).filter(Boolean))];
    const entries = groups.length
        ? groups.slice(0, 6).map(name => ({ name, query: name, category: name }))
        : [...new Map(state.products.map(product => [product.Name, { name: product.Name, query: product.Name, category: '' }])).values()].slice(0, 6);
    const icons = ['▣', '⌨', '◉', '▤', '♫', '✦'];
    root.innerHTML = entries.map((entry, index) => `<button class="quick-category-card" type="button" data-quick-query="${html(entry.query)}" data-quick-category="${html(entry.category)}"><span class="quick-category-icon">${icons[index % icons.length]}</span><strong>${html(entry.name)}</strong><small>Shop now <span>↗</span></small></button>`).join('');
}

function filteredProducts() {
    const query = $('#productSearch').value.trim().toLowerCase();
    const category = $('#categoryFilters').dataset.active || 'All items';
    return state.products.filter(product => {
        const matchesCategory = category === 'All items' || product.Category__c === category;
        const text = [product.Name, product.Product_Code__c, product.Description__c].join(' ').toLowerCase();
        return matchesCategory && (!query || text.includes(query));
    });
}

function sortedPartnerOffers(product) {
    const offers = [...(product.partnerOffers || [])].filter(offer => offer.active && Number(offer.availableStock) > 0 && Number(offer.sellingPrice) > 0);
    if (state.offerSort === 'price-asc') offers.sort((a, b) => a.sellingPrice - b.sellingPrice || a.partnerName.localeCompare(b.partnerName));
    else if (state.offerSort === 'price-desc') offers.sort((a, b) => b.sellingPrice - a.sellingPrice || a.partnerName.localeCompare(b.partnerName));
    else if (state.offerSort === 'availability') offers.sort((a, b) => b.availableStock - a.availableStock || a.sellingPrice - b.sellingPrice);
    else offers.sort((a, b) => a.sellingPrice - b.sellingPrice || a.partnerName.localeCompare(b.partnerName));
    return offers;
}

function renderProducts() {
    const products = filteredProducts();
    const grid = $('#productGrid');
    grid.innerHTML = products.map((product, index) => {
        const offers = sortedPartnerOffers(product);
        let selectedOfferId = state.selectedOffers.get(product.Id);
        if (!offers.some(offer => offer.partnerProductId === selectedOfferId)) {
            selectedOfferId = offers[0]?.partnerProductId || '';
            if (selectedOfferId) state.selectedOffers.set(product.Id, selectedOfferId);
            else state.selectedOffers.delete(product.Id);
        }
        const selectedOffer = offers.find(offer => offer.partnerProductId === selectedOfferId);
        const quantity = state.cart.get(product.Id) || 0;
        const preview = String(product.Id).startsWith('preview-');
        const globalInventory = !preview && offers.length === 0 && product.Active__c === true;
        const available = Number(selectedOffer?.availableStock ?? ((preview || globalInventory) ? product.Available_Quantity__c : 0) ?? 0);
        const canAdd = selectedOffer ? available > 0 : (preview || globalInventory) && available > 0 && Number(product.Unit_Price__c) > 0;
        const description = product.Description__c || 'A useful everyday essential, chosen for quality and lasting utility.';
        const stockLabel = preview ? 'Preview item' : offers.length ? `${offers.length} ${offers.length === 1 ? 'seller' : 'sellers'}` : globalInventory ? 'Store inventory' : 'Unavailable';
        const productPrice = selectedOffer?.sellingPrice ?? offers[0]?.sellingPrice ?? product.Unit_Price__c;
        const offerChoices = offers.length ? `<fieldset class="seller-offers"><legend>Choose your seller</legend>${offers.map(offer => `<label class="seller-offer${offer.partnerProductId === selectedOfferId ? ' is-selected' : ''}"><input type="radio" name="seller-${html(product.Id)}" data-select-offer="${html(product.Id)}" value="${html(offer.partnerProductId)}" ${offer.partnerProductId === selectedOfferId ? 'checked' : ''}><span class="seller-offer-copy"><strong>${html(offer.partnerName)}</strong><small>${Number(offer.availableStock)} available${offer.partnerSku ? ` · SKU ${html(offer.partnerSku)}` : ''}</small></span><strong class="seller-offer-price">${money(offer.sellingPrice)}</strong></label>`).join('')}</fieldset>` : `<p class="no-seller-offers">${preview ? 'Seller prices appear after the store connects to Salesforce.' : globalInventory ? 'Sold from Field &amp; Form store inventory.' : 'No available inventory for this product.'}</p>`;
        return `<article class="product-card">
            <div class="product-image ${productArtClass(product, index)}" aria-hidden="true"><span class="product-ribbon">${html(product.Product_Code__c || 'F&amp;F ESSENTIAL')}</span><span class="stock-badge${available <= Number(product.Reorder_Level__c || 0) && !preview ? ' low' : ''}"></span><div class="product-shape"><span class="shape-mark">F&amp;F</span><span class="shape-lines">EVERYDAY<br>ESSENTIALS</span><span class="shape-code">${String(index + 1).padStart(2, '0')} / FIELD</span></div></div>
            <div class="product-info"><div class="product-meta"><span>${html(product.Product_Code__c || 'FIELD & FORM')}</span><span>${html(stockLabel)}</span></div>
            <h3 class="product-name">${html(product.Name)}</h3><p class="product-description">${html(description)}</p>
            ${offerChoices}<div class="product-buy"><strong class="product-price">${productPrice == null ? 'Unavailable' : money(productPrice)}</strong><button class="add-to-bag" type="button" data-add="${html(product.Id)}" aria-label="Add ${html(product.Name)} to cart${preview ? ' (preview only)' : globalInventory ? ' from store inventory' : ' from selected seller'}" title="${preview ? 'Preview only — connect Salesforce to place an order' : globalInventory ? 'Add from Field & Form store inventory' : 'Add from selected seller to cart'}" ${!canAdd ? 'disabled' : ''}><svg viewBox="0 0 24 24" aria-hidden="true"><path d="M3 4h2l2.1 10.1a2 2 0 0 0 2 1.6h7.8a2 2 0 0 0 1.9-1.4L21 8H6"/><circle cx="10" cy="20" r="1"/><circle cx="18" cy="20" r="1"/></svg>${quantity ? `<b class="product-cart-quantity" aria-label="${quantity} in cart">${quantity}</b>` : ''}</button></div></div>
        </article>`;
    }).join('');
    $('#emptyState').classList.toggle('hidden', products.length > 0);
    $('#catalogStatus').textContent = `${products.length} ${products.length === 1 ? 'piece' : 'pieces'} in the collection`;
}

function renderCart() {
    const rows = [...state.cart.entries()].map(([id, quantity]) => {
        const product = state.products.find(item => item.Id === id);
        const offer = product?.partnerOffers?.find(item => item.partnerProductId === state.selectedOffers.get(id));
        const preview = String(product?.Id || '').startsWith('preview-');
        const unitPrice = Number(offer?.sellingPrice ?? (preview || !state.selectedOffers.has(id) ? product?.Unit_Price__c : 0) ?? 0);
        const sellerName = offer?.partnerName || (preview ? 'Preview inventory' : 'Field & Form store inventory');
        return { product, offer, quantity, preview, unitPrice, sellerName };
    }).filter(row => row.product);
    const count = rows.reduce((sum, row) => sum + row.quantity, 0);
    const subtotal = rows.reduce((sum, row) => sum + row.unitPrice * row.quantity, 0);
    $('#cartCount').textContent = String(count);
    $('#cartHeadingCount').textContent = `(${count})`;
    $('#cartEmpty').classList.toggle('hidden', rows.length > 0);
    $('#cartSummary').classList.toggle('hidden', rows.length === 0);
    $('#cartItems').innerHTML = rows.map(({ product, quantity, unitPrice, sellerName, preview }) => `<div class="cart-line"><div class="cart-line-art ${productArtClass(product, 1)}"><span class="art-wordmark">F&amp;F</span></div><div class="cart-line-copy"><strong>${html(product.Name)}</strong><small>${html(sellerName)}${preview ? ' · preview only' : ''} · ${money(unitPrice)} each</small><div class="quantity-control"><button type="button" data-quantity="${html(product.Id)}" data-change="-1" aria-label="Remove one ${html(product.Name)}">−</button><span>${quantity}</span><button type="button" data-quantity="${html(product.Id)}" data-change="1" aria-label="Add one ${html(product.Name)}">+</button><button class="remove-line" type="button" data-remove="${html(product.Id)}">Remove</button></div></div><strong class="cart-line-total">${money(unitPrice * quantity)}</strong></div>`).join('');
    $('#cartSubtotal').textContent = money(subtotal);
    renderProducts();
}

function scrollToBag() {
    $('#shoppingBag').scrollIntoView({ behavior: 'smooth', block: 'start' });
}

function renderConnection() {
    const connected = Boolean(state.status?.connected);
    const preview = !connected;
    $('#connectionPill').classList.toggle('is-connected', connected);
    $('#connectionPill').classList.toggle('is-preview', !connected);
    $('#connectionPill').querySelector('span').textContent = connected ? 'Salesforce live' : 'Preview store';
    $('#previewBanner').classList.toggle('hidden', !preview);
    $('#adminConnectionDot').classList.toggle('is-connected', connected);
    $('#adminConnectionTitle').textContent = connected ? 'Salesforce connected' : 'Not connected';
    $('#adminConnectionHelp').textContent = connected ? 'Live product stock and orders are enabled.' : state.status?.oauthConfigured ? 'Connect Salesforce to load live products and accept orders.' : 'Add the External Client App details to website/.env first.';
    $('#connectSalesforceButton').classList.toggle('hidden', connected);
    $('#disconnectSalesforceButton').classList.toggle('hidden', !connected);
    $('#refreshOrdersButton').disabled = !connected;
    $('#refreshAdminRecords').disabled = !connected;
    $('#productForm').querySelectorAll('input,textarea,button').forEach(input => input.disabled = !connected);
    $('#productUpdateForm').querySelectorAll('input,select,button').forEach(input => input.disabled = !connected);
    $('#partnerCreateForm').querySelectorAll('input,button').forEach(input => input.disabled = !connected);
    $('#partnerOfferForm').querySelectorAll('input,select,button').forEach(input => input.disabled = !connected);
    $('#customerLoginHelp').textContent = connected
        ? 'Sign in to view your saved orders and track their status.'
        : 'You can browse as a guest. Connect Salesforce to create accounts and place live orders.';
}

function setCustomerLoginGate(required) {
    const dialog = $('#customerLoginModal');
    dialog.classList.toggle('login-required', required);
    if (!dialog.open) dialog.showModal();
}

function openCustomerAccount() {
    setCustomerLoginGate(!state.customerProfile);
}

function showCustomerAuthView(view) {
    $('#customerPasswordForm').classList.toggle('hidden', view !== 'sign-in');
    $('#customerRegistrationForm').classList.toggle('hidden', view !== 'register');
    setError($('#customerLoginError'));
    setError($('#customerRegistrationError'));
}

function renderCustomerProfile() {
    const profile = state.customerProfile;
    const name = profile?.name?.trim() || '';
    $('#customerSignIn').textContent = profile ? `Hi, ${name.split(/\s+/)[0] || 'there'}` : 'Sign in';
    $('#customerLoginTitle').textContent = profile ? 'Your account' : 'Sign in';
    $('#customerSignedOutView').classList.toggle('hidden', Boolean(profile));
    $('#customerSignedInView').classList.toggle('hidden', !profile);
    if (profile) {
        $('#customerProfileName').textContent = profile.name || 'Customer account';
        $('#customerProfileEmail').textContent = profile.email || '';
    } else {
        $('#customerOrderList').innerHTML = '<p class="form-help">Sign in to load your orders.</p>';
        setError($('#customerOrdersError'));
    }
}

function renderCustomerOrders(orders) {
    const list = $('#customerOrderList');
    if (!orders.length) {
        list.innerHTML = '<p class="form-help">No past orders are linked to this account yet.</p>';
        return;
    }
    list.innerHTML = orders.map(order => {
        const date = order.date ? new Date(`${order.date}T00:00:00`).toLocaleDateString() : 'Date unavailable';
        const items = (order.items || []).map(item => `<li><span>${html(item.productName)} <small>from ${html(item.partnerName || 'seller')}</small> × ${Number(item.quantity) || 0}</span><strong>${money(item.lineTotal)}</strong></li>`).join('');
        const status = String(order.status || 'Unknown');
        const normalized = status.toLowerCase();
        const steps = ['Submitted', 'Approved', 'Processing', 'Completed'];
        const exceptional = ['rejected', 'cancelled', 'canceled', 'draft'].includes(normalized);
        const activeStep = normalized === 'completed' ? 3 : normalized === 'processing' ? 2 : normalized === 'approved' ? 1 : 0;
        const progress = exceptional
            ? `<p class="customer-tracking-note">${normalized === 'draft' ? 'This order is still a draft and has not been submitted.' : `This order was ${html(status.toLowerCase())}. Contact us if you need help.`}</p>`
            : `<ol class="customer-order-progress" aria-label="Order status progress">${steps.map((step, index) => `<li class="${index < activeStep ? 'is-complete' : ''} ${index === activeStep ? 'is-current' : ''}"><span aria-hidden="true">${index < activeStep ? '✓' : index + 1}</span><small>${step}</small></li>`).join('')}</ol><p class="customer-tracking-note">Status: ${html(status)}. Carrier or delivery tracking details aren’t connected yet.</p>`;
        return `<details class="customer-order-card"><summary><span><strong>${html(order.number)}</strong><small>${html(date)}</small></span><span class="customer-order-summary"><span class="order-status-pill">${html(status)}</span><strong>${money(order.total)}</strong></span></summary><div class="customer-order-meta"><span>Approval: ${html(order.approvalStatus || 'Not available')}</span></div>${progress}${items ? `<ul class="customer-order-items">${items}</ul>` : '<p class="form-help">No line details are available for this order.</p>'}</details>`;
    }).join('');
}

async function loadCustomerOrders() {
    if (!state.customerProfile) return;
    const list = $('#customerOrderList');
    const error = $('#customerOrdersError');
    const button = $('#refreshCustomerOrders');
    setError(error);
    list.innerHTML = '<p class="form-help">Loading your past orders…</p>';
    button.disabled = true;
    try {
        const data = await api('/api/customer-orders');
        renderCustomerOrders(data.orders || []);
    } catch (err) {
        list.innerHTML = '';
        setError(error, err.message);
    } finally {
        button.disabled = false;
    }
}

function applyCustomerProfile(profile) {
    state.customerProfile = profile;
    const form = $('#checkoutForm');
    form.elements.name.value = profile.name || '';
    form.elements.email.value = profile.email || '';
    form.elements.phone.value = profile.phone || '';
    form.elements.billingAddress.value = profile.billingAddress || '';
    form.elements.customerType.value = profile.customerType === 'Business' ? 'Business' : 'Individual';
    form.elements.businessName.value = profile.businessName || '';
    form.elements.customerType.dispatchEvent(new Event('change'));
    renderCustomerProfile();
}

async function refreshCatalog() {
    const [status, catalog] = await Promise.all([api('/api/status'), api('/api/products')]);
    state.status = status;
    state.source = catalog.source;
    state.products = catalog.products || [];
    state.currency = status.currency || 'INR';
    renderConnection();
    renderCategories();
    renderQuickCategories();
    renderProducts();
    renderCart();
    renderAdminProductOptions();
}

function cartStorageKey(email = state.customerProfile?.email) {
    return email ? `field-form-cart:${email.trim().toLowerCase()}` : GUEST_CART_KEY;
}

function readStoredCart(key) {
    try {
        const saved = JSON.parse(localStorage.getItem(key) || '[]');
        return Array.isArray(saved) ? saved : [];
    } catch { return []; }
}

function serializeCart() {
    return [...state.cart.entries()].map(([productId, quantity]) => ({
        productId,
        partnerProductId: state.selectedOffers.get(productId) || null,
        quantity
    }));
}

function applySavedCart(items) {
    const availableIds = new Set(state.products.map(product => product.Id));
    state.selectedOffers.clear();
    state.cart = new Map((items || [])
        .filter(item => availableIds.has(item.productId) && Number.isInteger(Number(item.quantity)) && Number(item.quantity) > 0)
        .map(item => [item.productId, Number(item.quantity)]));
    for (const item of items || []) {
        const product = state.products.find(row => row.Id === item.productId);
        if (product?.partnerOffers?.some(offer => offer.partnerProductId === item.partnerProductId)) {
            state.selectedOffers.set(item.productId, item.partnerProductId);
        }
    }
    renderProducts();
    renderCart();
    renderAdminProductOptions();
}

async function restoreCustomerProgress(profile) {
    const guestCart = readStoredCart(GUEST_CART_KEY);
    const saved = await api('/api/customer-progress');
    const merged = new Map((saved.cart || []).map(item => [item.productId, { ...item, quantity: Number(item.quantity) }]));
    for (const item of guestCart) {
        const prior = merged.get(item.productId);
        if (!prior || prior.partnerProductId === item.partnerProductId) {
            merged.set(item.productId, { ...item, quantity: (prior?.quantity || 0) + Number(item.quantity || 0) });
        } else {
            merged.set(item.productId, item);
        }
    }
    const cart = [...merged.values()];
    applySavedCart(cart);
    localStorage.setItem(cartStorageKey(profile.email), JSON.stringify(cart));
    if (guestCart.length) {
        await api('/api/customer-progress', { method: 'PUT', body: JSON.stringify({ cart }) });
        localStorage.removeItem(GUEST_CART_KEY);
    }
}

async function restoreGuestCart() {
    applySavedCart(readStoredCart(GUEST_CART_KEY));
}

function scheduleCartSave() {
    const cart = serializeCart();
    localStorage.setItem(cartStorageKey(), JSON.stringify(cart));
    clearTimeout(customerCartSaveTimer);
    if (!state.customerProfile) return;
    customerCartSaveTimer = setTimeout(async () => {
        try {
            await api('/api/customer-progress', { method: 'PUT', body: JSON.stringify({ cart }) });
            localStorage.removeItem(GUEST_CART_KEY);
        } catch (error) {
            toast(`Your cart is saved on this device. ${error.message}`);
        }
    }, 300);
}

function formData(form) {
    return Object.fromEntries(new FormData(form).entries());
}

function assistantToggle(open) {
    const panel = $('#assistantPanel');
    const launch = $('#assistantLaunch');
    const isOpen = panel.classList.contains('is-open');
    const next = open === undefined ? !isOpen : open;
    panel.classList.toggle('is-open', next);
    launch.classList.toggle('is-open', next);
    launch.setAttribute('aria-expanded', String(next));
    panel.setAttribute('aria-hidden', String(!next));
    if (next) {
        $('#assistantInput').focus();
        if (!$('#assistantBody').dataset.seeded) {
            $('#assistantBody').dataset.seeded = '1';
            if (!state.status?.connected) assistantPush('I can only answer questions after the store admin connects Salesforce.', 'bot');
        }
    }
}

function assistantPush(text, who = 'bot') {
    const body = $('#assistantBody');
    const wrap = document.createElement('div');
    wrap.className = `assistant-message assistant-message-${who}`;
    const bubble = document.createElement('div');
    bubble.className = 'assistant-bubble';
    bubble.textContent = text;
    const avatar = document.createElement('span');
    avatar.className = 'assistant-avatar';
    avatar.textContent = who === 'user' ? 'You' : '✦';
    wrap.appendChild(avatar);
    wrap.appendChild(bubble);
    body.appendChild(wrap);
    body.scrollTop = body.scrollHeight;
}

function assistantThinking(on) {
    const body = $('#assistantBody');
    if (on) {
        const wrap = document.createElement('div');
        wrap.className = 'assistant-thinking';
        wrap.innerHTML = '<span></span><span></span><span></span>';
        body.appendChild(wrap);
        body.scrollTop = body.scrollHeight;
    } else {
        const existing = body.querySelector('.assistant-thinking');
        if (existing) existing.remove();
    }
}

function startsSupportCaseRequest(question) {
    return /\b(?:create|open|raise|file|submit|log)\b[\s\S]{0,50}\b(?:support\s+)?(?:ticket|case)\b/i.test(question)
        || /\b(?:ticket|case)\b[\s\S]{0,35}\b(?:create|open|raise|file|submit)\b/i.test(question);
}

function startSupportCaseFlow() {
    if (!state.status?.connected) {
        assistantPush('I can create a support ticket once the store is connected to Salesforce.', 'bot');
        return;
    }
    state.caseFlow = { step: 'subject', subject: '', description: '', name: '', email: '' };
    assistantPush('I can create a Salesforce support case. What short title should I use for the issue?', 'bot');
}

async function continueSupportCaseFlow(answer) {
    const flow = state.caseFlow;
    const value = answer.trim();
    if (/^(cancel|stop|never mind|nevermind)$/i.test(value)) {
        state.caseFlow = null;
        assistantPush('Okay, I cancelled the support ticket request. No case was created.', 'bot');
        return;
    }

    if (flow.step === 'subject') {
        if (value.length < 5 || value.length > 120) {
            assistantPush('Please enter a short title between 5 and 120 characters.', 'bot');
            return;
        }
        flow.subject = value;
        flow.step = 'description';
        assistantPush('Please describe what happened and what help you need. Leave out passwords and payment details.', 'bot');
        return;
    }
    if (flow.step === 'description') {
        if (value.length < 20 || value.length > 2000) {
            assistantPush('Please add at least 20 characters of detail (up to 2,000).', 'bot');
            return;
        }
        flow.description = value;
        flow.step = 'name';
        assistantPush('What name should support see on the case? You can reply “skip”.', 'bot');
        return;
    }
    if (flow.step === 'name') {
        flow.name = /^skip$/i.test(value) ? '' : value;
        if (flow.name.length > 120) {
            assistantPush('Please use a name under 120 characters, or reply “skip”.', 'bot');
            return;
        }
        flow.step = 'email';
        assistantPush('What email may support use to follow up? It is optional; reply “skip” to omit it.', 'bot');
        return;
    }
    if (flow.step === 'email') {
        flow.email = /^skip$/i.test(value) ? '' : value;
        if (flow.email && !/^\S+@\S+\.\S+$/.test(flow.email)) {
            assistantPush('That email does not look valid. Please try again or reply “skip”.', 'bot');
            return;
        }
        flow.step = 'confirm';
        const contactLine = flow.email ? `Follow-up email: ${flow.email}.` : 'No follow-up email was provided.';
        const nameLine = flow.name ? `Name: ${flow.name}. ` : '';
        assistantPush(`Please review the case: “${flow.subject}”. Details: ${flow.description} ${nameLine}${contactLine} Reply YES to create this Salesforce case, or CANCEL to discard it.`, 'bot');
        return;
    }
    if (flow.step === 'confirm') {
        if (!/^(yes|yes please|create|submit|confirm|go ahead)$/i.test(value)) {
            assistantPush('Reply YES to create this case, or CANCEL to discard it.', 'bot');
            return;
        }
        flow.step = 'submitting';
        assistantThinking(true);
        try {
            const result = await api('/api/cases', {
                method: 'POST',
                body: JSON.stringify({ subject: flow.subject, description: flow.description, name: flow.name, email: flow.email })
            });
            state.caseFlow = null;
            assistantPush(`Your support case was created in Salesforce. Case reference: ${result.caseId}.`, 'bot');
        } catch (error) {
            flow.step = 'confirm';
            assistantPush(error.message || 'I could not create the support case. Please try again.', 'bot');
        } finally {
            assistantThinking(false);
        }
    }
}

async function assistantAsk(event) {
    event.preventDefault();
    const input = $('#assistantInput');
    const question = input.value.trim();
    if (!question) return;
    assistantPush(question, 'user');
    input.value = '';
    if (state.caseFlow) {
        if (state.caseFlow.step === 'submitting') return;
        await continueSupportCaseFlow(question);
        return;
    }
    if (startsSupportCaseRequest(question)) {
        startSupportCaseFlow();
        return;
    }
    assistantThinking(true);
    const orderQuestion = /\b(order|invoice|track|tracking|shipment|delivery)\b/i.test(question);
    const productQuestion = /\b(product|price|cost|stock|available|availability|inventory|quantity|reorder|laptop|mouse|keyboard|monitor|headphones?)\b/i.test(question)
        || /\b[A-Z]{2,8}-\d{3,}\b/i.test(question);
    try {
        let data;
        if (orderQuestion) {
            data = await api('/api/assistant/order', { method: 'POST', body: JSON.stringify({ question }) });
        } else if (state.status?.connected && state.status?.geminiConfigured) {
            data = await api('/api/chat', { method: 'POST', body: JSON.stringify({ message: question }) });
        } else if (productQuestion || !state.status?.geminiConfigured) {
            data = await api('/api/assistant/query', { method: 'POST', body: JSON.stringify({ question }) });
        } else {
            assistantPush('I can help with product prices, stock, and order tracking. Ask about a product, or sign in to track an order.', 'bot');
            return;
        }
        assistantPush(data.answer || data.resultText || 'I could not find an answer.', 'bot');
    } catch (error) {
        assistantPush(error.message || 'I could not answer that question.', 'bot');
    } finally {
        assistantThinking(false);
    }
}

function setBusy(button, busy, label) {
    if (busy) {
        button.dataset.originalLabel = button.innerHTML;
        button.disabled = true;
        button.textContent = label;
    } else {
        button.disabled = false;
        button.innerHTML = button.dataset.originalLabel || label;
    }
}

function renderOrderDashboard(data) {
    const metrics = data.metrics || {};
    $('#activeOrderCount').textContent = String(metrics.active || 0);
    $('#approvalOrderCount').textContent = String(metrics.awaitingApproval || 0);
    $('#processingOrderCount').textContent = String(metrics.processing || 0);
    $('#activeOrderValue').textContent = money(metrics.activeValue || 0);
    $('#orderMetrics').classList.remove('hidden');
    const rows = data.orders || [];
    $('#orderDashboardRows').innerHTML = rows.length ? rows.map(order => {
        const date = order.date ? new Date(order.date).toLocaleDateString() : '—';
        const discountNote = order.discountCode ? `<small>${html(order.discountCode)} (${Number(order.discountPercent || 0)}% off)</small>` : '';
        const actionCell = order.approvalWorkItemAvailable
            ? `<div class="admin-row-actions"><button type="button" class="button button-light admin-decision-btn" data-order-id="${html(order.id)}" data-decision="Approve">Approve</button><button type="button" class="button button-light admin-decision-btn is-reject" data-order-id="${html(order.id)}" data-decision="Reject">Reject</button></div>`
            : order.approvalStatus === 'Pending (no active request)'
                ? '<small>No active Salesforce approval request</small>'
                : `<small>${html(order.syncStatus || 'Not Synced')}</small>`;
        return `<tr><td><strong>${html(order.number)}</strong><small>${html(date)}</small></td><td>${html(order.customerName)}</td><td><span class="order-status-pill">${html(order.status)}</span></td><td>${html(order.approvalStatus)}${discountNote}</td><td>${money(order.total)}</td><td>${actionCell}</td></tr>`;
    }).join('') : '<tr><td colspan="6">No orders have been placed yet.</td></tr>';
}

function renderAdminProductOptions() {
    const select = $('#adminProductSelect');
    if (!select) return;
    const liveProducts = state.products.filter(product => !String(product.Id).startsWith('preview-'));
    if (!liveProducts.length) {
        select.innerHTML = '<option value="">Connect Salesforce to load products</option>';
        return;
    }
    const previous = select.value;
    select.innerHTML = liveProducts.map(product => `<option value="${html(product.Id)}">${html(product.Name)} (${html(product.Product_Code__c)}) — Stock: ${Number(product.Available_Quantity__c || 0)}</option>`).join('');
    if (previous && liveProducts.some(product => product.Id === previous)) select.value = previous;
    syncAdminProductForm();
}

function syncAdminProductForm() {
    const select = $('#adminProductSelect');
    if (!select) return;
    const selected = state.products.find(product => product.Id === select.value);
    if (!selected) return;
    $('#adminEditPrice').value = Number(selected.Unit_Price__c ?? 0);
    $('#adminEditStock').value = Number(selected.Available_Quantity__c ?? 0);
    $('#adminEditReorder').value = Number(selected.Reorder_Level__c ?? 0);
    $('#adminEditActive').value = selected.Active__c === false ? 'false' : 'true';
}

async function previewCheckoutDiscount() {
    const preview = $('#checkoutDiscountPreview');
    const code = $('#checkoutDiscountCode').value.trim();
    if (!code) {
        preview.classList.add('hidden');
        preview.innerHTML = '';
        return;
    }
    const items = serializeCart();
    if (!items.length) return;
    preview.classList.remove('hidden');
    preview.textContent = 'Checking discount code…';
    try {
        const result = await api('/api/discounts/validate', {
            method: 'POST',
            body: JSON.stringify({ discountCode: code, items })
        });
        const approvalNote = result.discountPercent > 40 ? '<small>This partner discount is approved, so your order can be submitted immediately.</small>' : '';
        preview.innerHTML = `<div><span>${html(result.partnerName)} (${html(result.discountCode)} — ${result.discountPercent}% off)</span><strong>−${money(result.discountAmount)}</strong></div><div><span>Estimated total after discount</span><strong>${money(result.finalTotal)}</strong></div>${approvalNote}`;
    } catch (error) {
        preview.innerHTML = `<span class="discount-preview-error">${html(error.message)}</span>`;
    }
}

async function loadOrderDashboard() {
    const key = $('#adminKeyInput').value || sessionStorage.getItem('storeAdminKey') || '';
    const error = $('#ordersDashboardError');
    const button = $('#refreshOrdersButton');
    setError(error);
    if (!key) return setError(error, 'Enter the website admin key above to view orders.');
    sessionStorage.setItem('storeAdminKey', key);
    setBusy(button, true, 'Loading…');
    try {
        const data = await api('/api/admin/orders', { headers: { 'x-admin-key': key } });
        renderOrderDashboard(data);
    } catch (err) {
        setError(error, err.message);
    } finally {
        setBusy(button, false, 'Refresh');
        button.disabled = !state.status?.connected;
    }
}

const adminRecordColumns = {
    analytics: [['Status', 'status'], ['Orders', 'orders'], ['Order value', 'value', 'money'], ['Awaiting approval', 'approvals']],
    inventory: [['Product', 'Name'], ['SKU', 'Product_Code__c'], ['Stock', 'Available_Quantity__c'], ['Reorder at', 'Reorder_Level__c'], ['Unit price', 'Unit_Price__c', 'money'], ['Status', 'Active__c', 'active']],
    partnerOffers: [['Offer', 'Name'], ['Partner', 'Partner__r.Name'], ['Product', 'Product__r.Name'], ['Partner SKU', 'Partner_SKU__c'], ['Selling price', 'Selling_Price__c', 'money'], ['Stock', 'Available_Stock__c'], ['Reorder at', 'Reorder_Level__c'], ['Status', 'Is_Active__c', 'active']],
    customers: [['Customer', 'Name'], ['Business', 'Business_Name__c'], ['Type', 'Customer_Type__c'], ['Email', 'Email__c'], ['Phone', 'Phone__c']],
    partners: [['Partner', 'Name'], ['Discount code', 'Discount_Code__c'], ['Discount', 'Discount_Percent__c', 'percent'], ['Email', 'Partner_Email__c'], ['Approval', 'Approval_Status__c', 'partnerApproval']],
    invoices: [['Invoice', 'Name'], ['Order', 'Sales_Order__r.Name'], ['Date', 'Invoice_Date__c'], ['Amount', 'Invoice_Amount__c', 'money'], ['Sync', 'Sync_Status__c'], ['External reference', 'External_Invoice_ID__c']]
};

function adminRecordValue(record, column) {
    const [label, key, format] = column;
    const value = key === 'Sales_Order__r.Name' ? record.Sales_Order__r?.Name
        : key === 'Partner__r.Name' ? record.Partner__r?.Name
            : key === 'Product__r.Name' ? record.Product__r?.Name : record[key];
    if (format === 'money') return money(value || 0);
    if (format === 'percent') return `${Number(value || 0)}%`;
    if (format === 'active') return value ? 'Active' : 'Inactive';
    return value == null || value === '' ? '—' : String(value);
}

function renderAdminRecordCell(record, column) {
    if (column[2] !== 'partnerApproval') return html(adminRecordValue(record, column));
    const status = html(record.Approval_Status__c || 'Pending');
    if (record.Approval_Status__c !== 'Pending') return status;
    if (!record.approvalWorkItemAvailable) return `${status}<small>Waiting for Salesforce approval request</small>`;
    const partnerId = html(record.Id);
    return `${status}<div class="admin-row-actions"><button type="button" class="button button-light partner-decision-btn" data-partner-id="${partnerId}" data-decision="Approve">Approve</button><button type="button" class="button button-light admin-decision-btn is-reject partner-decision-btn" data-partner-id="${partnerId}" data-decision="Reject">Reject</button></div>`;
}

function renderAdminRecords(data) {
    const view = data.view || $('#adminRecordView').value;
    const columns = adminRecordColumns[view] || [];
    $('#adminRecordHead').innerHTML = `<tr>${columns.map(([label]) => `<th>${html(label)}</th>`).join('')}</tr>`;
    const records = data.records || [];
    if (view === 'partnerOffers') {
        state.adminPartners = data.partners || state.adminPartners;
        renderPartnerOfferForm(records);
    }
    $('#adminRecordRows').innerHTML = records.length
        ? records.map(record => `<tr>${columns.map(column => `<td>${renderAdminRecordCell(record, column)}</td>`).join('')}</tr>`).join('')
        : `<tr><td colspan="${columns.length || 1}">${view === 'partners' ? 'No partner discount codes yet. Create one below to enable website discounts.' : 'No matching Salesforce records.'}</td></tr>`;
    const summary = $('#adminRecordSummary');
    summary.textContent = view === 'inventory'
        ? `${data.lowStock || 0} active products are at or below their reorder level.`
        : view === 'analytics'
            ? `Order status totals from the latest ${records.reduce((total, record) => total + Number(record.orders || 0), 0)} orders.`
            : view === 'partners'
                ? `${records.filter(record => record.Approval_Status__c === 'Pending').length} partner discount codes await approval.`
            : `${records.length} Salesforce records shown.`;
    $('#partnerCreateForm').classList.toggle('hidden', view !== 'partners');
    $('#partnerOfferForm').classList.toggle('hidden', view !== 'partnerOffers');
}

function renderPartnerOfferForm(records = []) {
    state.partnerOfferRecords = records;
    const offerSelect = $('#adminOfferSelect');
    const partnerSelect = $('#adminOfferPartner');
    const productSelect = $('#adminOfferProduct');
    if (!offerSelect || !partnerSelect || !productSelect) return;
    const previous = offerSelect.value;
    offerSelect.innerHTML = '<option value="">New partner offer</option>' + records.map(record => `<option value="${html(record.Id)}">${html(record.Product__r?.Name || 'Product')} · ${html(record.Partner__r?.Name || 'Partner')} · ${money(record.Selling_Price__c)}</option>`).join('');
    partnerSelect.innerHTML = state.adminPartners.map(partner => `<option value="${html(partner.Id)}">${html(partner.Name)}</option>`).join('');
    const products = state.products.filter(product => !String(product.Id).startsWith('preview-'));
    productSelect.innerHTML = products.map(product => `<option value="${html(product.Id)}">${html(product.Name)} (${html(product.Product_Code__c)})</option>`).join('');
    if (previous && records.some(record => record.Id === previous)) offerSelect.value = previous;
    syncPartnerOfferForm(records);
}

function syncPartnerOfferForm(records) {
    const form = $('#partnerOfferForm');
    if (!form) return;
    const record = records.find(item => item.Id === $('#adminOfferSelect').value);
    form.elements.partnerId.value = record?.Partner__c || state.adminPartners[0]?.Id || '';
    form.elements.productId.value = record?.Product__c || state.products.find(item => !String(item.Id).startsWith('preview-'))?.Id || '';
    form.elements.sellingPrice.value = record ? Number(record.Selling_Price__c || 0) : '';
    form.elements.availableStock.value = record ? Number(record.Available_Stock__c || 0) : '';
    form.elements.reorderLevel.value = record ? Number(record.Reorder_Level__c || 0) : '0';
    form.elements.partnerSku.value = record?.Partner_SKU__c || '';
    form.elements.active.value = record?.Is_Active__c === false ? 'false' : 'true';
    $('#savePartnerOfferButton').textContent = record ? 'Update partner offer ↗' : 'Create partner offer ↗';
}

async function loadAdminRecords() {
    const key = $('#adminKeyInput').value || sessionStorage.getItem('storeAdminKey') || '';
    const error = $('#adminRecordsError');
    const button = $('#refreshAdminRecords');
    setError(error);
    if (!key) return setError(error, 'Enter the website admin key above to view Salesforce records.');
    sessionStorage.setItem('storeAdminKey', key);
    setBusy(button, true, 'Loading…');
    try {
        const view = $('#adminRecordView').value;
        const data = await api(`/api/admin/records?view=${encodeURIComponent(view)}`, { headers: { 'x-admin-key': key } });
        renderAdminRecords(data);
    } catch (err) {
        setError(error, err.message);
    } finally {
        setBusy(button, false, 'Load view');
    }
}

async function createPartnerDiscount(event) {
    event.preventDefault();
    const form = event.currentTarget;
    const error = $('#partnerCreateError');
    const button = $('#createPartnerButton');
    setError(error);
    const key = $('#adminKeyInput').value || sessionStorage.getItem('storeAdminKey') || '';
    if (!key) return setError(error, 'Enter the website admin key above first.');
    const values = Object.fromEntries(new FormData(form).entries());
    setBusy(button, true, 'Creating…');
    try {
        const result = await api('/api/admin/partners', {
            method: 'POST',
            headers: { 'x-admin-key': key },
            body: JSON.stringify({ ...values, discountPercent: Number(values.discountPercent) })
        });
        form.reset();
        form.elements.discountPercent.value = '50';
        toast(result.approvalStatus === 'Pending'
            ? `Created ${result.discountCode} (${result.discountPercent}% off). The partner offer is waiting for approval and cannot be used yet.`
            : `Created ${result.discountCode} (${result.discountPercent}% off).`);
        await loadAdminRecords();
    } catch (err) {
        setError(error, err.message);
    } finally {
        setBusy(button, false, 'Create discount');
    }
}

function startCheckout() {
    if (!state.status?.connected) {
        toast('Preview items can be added to your bag. Connect Salesforce in Store admin to place an order.');
        return;
    }
    if (!state.cart.size) return;
    $('#checkoutDiscountPreview').classList.add('hidden');
    $('#checkoutDiscountPreview').innerHTML = '';
    $('#checkoutModal').showModal();
}

function showOrderResult(result) {
    $('#resultTitle').textContent = 'Thank you.';
    $('#resultCopy').textContent = 'Your order has been created in Salesforce. We’ll use the details you provided to follow up.';
    $('#resultOrderNumber').textContent = result.orderNumber || 'Submitted';
    $('#resultStatus').textContent = result.status || 'Submitted';
    $('#resultApproval').textContent = result.approvalStatus || 'Not Required';
    $('#resultTotal').textContent = money(result.total);
    $('#resultModal').showModal();
}

$('#year').textContent = new Date().getFullYear();
$('#assistantLaunch').addEventListener('click', () => assistantToggle());
$('#assistantClose').addEventListener('click', () => assistantToggle(false));
$('#assistantForm').addEventListener('submit', assistantAsk);
$('#productSearch').addEventListener('input', renderProducts);

$('#quickCategoryGrid').addEventListener('click', event => {
    const card = event.target.closest('[data-quick-query]');
    if (!card) return;
    if (card.dataset.quickCategory) {
        $('#categoryFilters').dataset.active = card.dataset.quickCategory;
        $('#categoryFilters').querySelectorAll('.category-chip').forEach(chip => chip.classList.toggle('is-active', chip.dataset.category === card.dataset.quickCategory));
        $('#productSearch').value = '';
    } else {
        $('#categoryFilters').dataset.active = 'All items';
        $('#categoryFilters').querySelectorAll('.category-chip').forEach((chip, index) => chip.classList.toggle('is-active', index === 0));
        $('#productSearch').value = card.dataset.quickQuery;
    }
    renderProducts();
    $('#catalog').scrollIntoView({ behavior: 'smooth', block: 'start' });
});
$('#categoryFilters').addEventListener('click', event => {
    const button = event.target.closest('[data-category]');
    if (!button) return;
    $('#categoryFilters').dataset.active = button.dataset.category;
    $('#categoryFilters').querySelectorAll('.category-chip').forEach(chip => chip.classList.toggle('is-active', chip === button));
    renderProducts();
});
$('#productGrid').addEventListener('click', event => {
    const button = event.target.closest('[data-add]');
    if (!button) return;
    const product = state.products.find(item => item.Id === button.dataset.add);
    if (!product) return;
    const offer = product.partnerOffers?.find(item => item.partnerProductId === state.selectedOffers.get(product.Id));
    const preview = String(product.Id).startsWith('preview-');
    const globalInventory = !preview && !sortedPartnerOffers(product).length && product.Active__c === true;
    if (!offer && !preview && !globalInventory) return toast('This product has no available inventory.');
    const inventorySource = offer ? 'partner' : preview ? 'preview' : 'global';
    const existingSource = [...state.cart.keys()].map(id => {
        const item = state.products.find(row => row.Id === id);
        if (String(id).startsWith('preview-')) return 'preview';
        return item?.partnerOffers?.some(row => row.partnerProductId === state.selectedOffers.get(id)) ? 'partner' : 'global';
    }).find(source => source !== inventorySource);
    if (existingSource) return toast('Please check out one inventory source at a time.');
    const current = state.cart.get(product.Id) || 0;
    const available = Number(offer?.availableStock ?? ((preview || globalInventory) ? product.Available_Quantity__c : 0) ?? 0);
    if (current >= available) return toast(offer ? `There is not enough stock from ${offer.partnerName} for another item.` : preview ? 'There is not enough preview stock for another item.' : 'There is not enough Field & Form store inventory for another item.');
    state.cart.set(product.Id, current + 1);
    renderCart();
    scheduleCartSave();
    toast(`${product.Name} added to your bag.`);
});
$('#productGrid').addEventListener('change', event => {
    const radio = event.target.closest('[data-select-offer]');
    if (!radio) return;
    const product = state.products.find(item => item.Id === radio.dataset.selectOffer);
    const offer = product?.partnerOffers?.find(item => item.partnerProductId === radio.value);
    if (!offer) return;
    if ((state.cart.get(product.Id) || 0) > Number(offer.availableStock || 0)) {
        radio.checked = false;
        const current = product.partnerOffers.find(item => item.partnerProductId === state.selectedOffers.get(product.Id));
        if (current) $('#productGrid').querySelector(`input[data-select-offer="${CSS.escape(product.Id)}"][value="${CSS.escape(current.partnerProductId)}"]`).checked = true;
        return toast(`The bag quantity is greater than ${offer.partnerName}'s available stock.`);
    }
    state.selectedOffers.set(product.Id, offer.partnerProductId);
    renderProducts();
    renderCart();
    scheduleCartSave();
});
$('#offerSort').addEventListener('change', event => {
    state.offerSort = event.target.value;
    renderProducts();
});
function updateCartFromEvent(event) {
    const remove = event.target.closest('[data-remove]');
    if (remove) state.cart.delete(remove.dataset.remove);
    const adjust = event.target.closest('[data-quantity]');
    if (adjust) {
        const id = adjust.dataset.quantity;
        const quantity = (state.cart.get(id) || 0) + Number(adjust.dataset.change);
        if (quantity < 1) state.cart.delete(id);
        else {
            const product = state.products.find(item => item.Id === id);
            const offer = product?.partnerOffers?.find(item => item.partnerProductId === state.selectedOffers.get(id));
            const preview = String(product?.Id || '').startsWith('preview-');
            const globalInventory = !preview && !sortedPartnerOffers(product || {}).length && product?.Active__c === true;
            const available = Number(offer?.availableStock ?? ((preview || globalInventory) ? product?.Available_Quantity__c : 0) ?? 0);
            if (quantity > available) return toast(preview ? 'There is not enough preview stock for that quantity.' : globalInventory ? 'There is not enough Field & Form store inventory for that quantity.' : 'There is not enough stock from the selected seller for that quantity.');
            state.cart.set(id, quantity);
        }
    }
    renderCart();
    scheduleCartSave();
}
$('#cartItems').addEventListener('click', updateCartFromEvent);
$('#cartToggle').addEventListener('click', scrollToBag);
$('#continueShopping').addEventListener('click', () => $('#productGrid').scrollIntoView({ behavior: 'smooth', block: 'start' }));
$('#checkoutOpen').addEventListener('click', startCheckout);
$('#checkoutForm').elements.customerType.addEventListener('change', event => {
    const business = event.currentTarget.value === 'Business';
    const field = $('#businessNameField');
    field.classList.toggle('hidden', !business);
    field.querySelector('input').disabled = !business;
    field.querySelector('input').required = business;
});
$('#customerSignIn').addEventListener('click', () => {
    renderCustomerProfile();
    showCustomerAuthView('sign-in');
    openCustomerAccount();
    if (state.customerProfile) loadCustomerOrders();
});
$('#refreshCustomerOrders').addEventListener('click', loadCustomerOrders);
$('#showRegistrationView').addEventListener('click', () => {
    $('#customerRegistrationForm').elements.email.value = $('#customerLoginEmail').value.trim();
    showCustomerAuthView('register');
});
$('#backToPasswordSignIn').addEventListener('click', () => showCustomerAuthView('sign-in'));
$('#continueAsGuest').addEventListener('click', () => {
    setCustomerLoginGate(false);
    $('#customerLoginModal').close();
    toast('Continuing as a guest. You can create an account later.');
});
$('#customerPasswordForm').addEventListener('submit', async event => {
    event.preventDefault();
    const button = $('#passwordSignInButton');
    setError($('#customerLoginError'));
    setBusy(button, true, 'Signing in…');
    try {
        const result = await api('/api/customer-login/password', {
            method: 'POST',
            body: JSON.stringify({ email: $('#customerLoginEmail').value.trim(), password: $('#customerLoginPassword').value })
        });
        applyCustomerProfile(result.profile);
        try { await restoreCustomerProgress(result.profile); }
        catch { toast('Signed in. Your saved cart could not be restored, but your orders are available.'); }
        await loadCustomerOrders();
        $('#customerLoginPassword').value = '';
        setCustomerLoginGate(false);
        toast('Signed in. Your past orders and status are ready.');
    } catch (error) { setError($('#customerLoginError'), error.message); }
    finally { setBusy(button, false, 'Sign in'); }
});
$('#customerRegistrationForm').addEventListener('submit', async event => {
    event.preventDefault();
    const form = event.currentTarget;
    const button = $('#registerCustomerButton');
    setError($('#customerRegistrationError'));
    setBusy(button, true, 'Creating account…');
    try {
        const result = await api('/api/customer-login/register', {
            method: 'POST',
            body: JSON.stringify({
                name: form.elements.name.value.trim(),
                email: form.elements.email.value.trim(),
                phone: form.elements.phone.value.trim(),
                password: form.elements.password.value
            })
        });
        form.reset();
        applyCustomerProfile(result.profile);
        try { await restoreCustomerProgress(result.profile); }
        catch { /* A new customer has no previously saved cart. */ }
        await loadCustomerOrders();
        setCustomerLoginGate(false);
        toast('Your account is ready.');
    } catch (error) { setError($('#customerRegistrationError'), error.message); }
    finally { setBusy(button, false, 'Create account'); }
});
$('#customerSignOut').addEventListener('click', async () => {
    clearTimeout(customerCartSaveTimer);
    const cart = serializeCart();
    localStorage.setItem(GUEST_CART_KEY, JSON.stringify(cart));
    try {
        await api('/api/customer-progress', { method: 'PUT', body: JSON.stringify({ cart }) });
        await api('/api/customer-login/logout', { method: 'POST' });
    }
    catch { /* The local profile is cleared even if the server session expired. */ }
    state.customerProfile = null;
    $('#checkoutForm').reset();
    renderCustomerProfile();
    $('#customerLoginEmail').value = '';
    $('#customerLoginPassword').value = '';
    $('#customerRegistrationForm').reset();
    showCustomerAuthView('sign-in');
    setCustomerLoginGate(true);
    toast('You have signed out. Sign in again to continue.');
});
$('#adminOpen').addEventListener('click', async () => {
    $('#adminKeyInput').value = sessionStorage.getItem('storeAdminKey') || '';
    $('#adminModal').showModal();
    try {
        state.status = await api('/api/status');
        renderConnection();
        if (state.status.connected && $('#adminKeyInput').value) await Promise.all([loadOrderDashboard(), loadAdminRecords()]);
    } catch (error) { setError($('#adminError'), error.message); }
});
$('#refreshOrdersButton').addEventListener('click', loadOrderDashboard);
$('#refreshAdminRecords').addEventListener('click', loadAdminRecords);
$('#adminRecordView').addEventListener('change', loadAdminRecords);
$('#partnerCreateForm').addEventListener('submit', createPartnerDiscount);
$('#adminOfferSelect').addEventListener('change', () => syncPartnerOfferForm(state.partnerOfferRecords));
$('#partnerOfferForm').addEventListener('submit', async event => {
    event.preventDefault();
    const form = event.currentTarget;
    const button = $('#savePartnerOfferButton');
    const error = $('#partnerOfferError');
    const key = $('#adminKeyInput').value || sessionStorage.getItem('storeAdminKey') || '';
    setError(error);
    if (!key) return setError(error, 'Enter the website admin key above first.');
    const values = Object.fromEntries(new FormData(form).entries());
    setBusy(button, true, 'Saving…');
    try {
        await api('/api/admin/partner-products', {
            method: 'POST',
            headers: { 'x-admin-key': key },
            body: JSON.stringify({ ...values, sellingPrice: Number(values.sellingPrice), availableStock: Number(values.availableStock), reorderLevel: Number(values.reorderLevel), active: values.active === 'true' })
        });
        sessionStorage.setItem('storeAdminKey', key);
        await refreshCatalog();
        await loadAdminRecords();
        toast(values.offerId ? 'Partner offer updated.' : 'Partner offer created.');
    } catch (err) {
        setError(error, err.message);
    } finally {
        setBusy(button, false, 'Save partner offer');
    }
});
$('#applyDiscountButton').addEventListener('click', previewCheckoutDiscount);
$('#checkoutDiscountCode').addEventListener('change', previewCheckoutDiscount);
$('#adminProductSelect').addEventListener('change', syncAdminProductForm);
$('#orderDashboardRows').addEventListener('click', async event => {
    const button = event.target.closest('.admin-decision-btn');
    if (!button) return;
    const key = $('#adminKeyInput').value || sessionStorage.getItem('storeAdminKey') || '';
    const error = $('#ordersDashboardError');
    setError(error);
    if (!key) return setError(error, 'Enter the website admin key above to process approvals.');
    const orderId = button.dataset.orderId;
    const decision = button.dataset.decision;
    setBusy(button, true, `${decision}…`);
    try {
        await api(`/api/admin/orders/${encodeURIComponent(orderId)}/decision`, {
            method: 'POST',
            headers: { 'x-admin-key': key },
            body: JSON.stringify({ decision })
        });
        toast(`Order ${decision === 'Approve' ? 'approved' : 'rejected'}.`);
        await Promise.all([loadOrderDashboard(), refreshCatalog()]);
    } catch (err) {
        setError(error, err.message);
    }
});
$('#adminRecordRows').addEventListener('click', async event => {
    const button = event.target.closest('.partner-decision-btn');
    if (!button) return;
    const key = $('#adminKeyInput').value || sessionStorage.getItem('storeAdminKey') || '';
    const error = $('#adminRecordsError');
    setError(error);
    if (!key) return setError(error, 'Enter the website admin key above to process partner approvals.');
    const partnerId = button.dataset.partnerId;
    const decision = button.dataset.decision;
    setBusy(button, true, `${decision}…`);
    try {
        const result = await api(`/api/admin/partners/${encodeURIComponent(partnerId)}/decision`, {
            method: 'POST',
            headers: { 'x-admin-key': key },
            body: JSON.stringify({ decision })
        });
        toast(`Partner discount ${result.discountCode || result.name} ${decision === 'Approve' ? 'approved' : 'rejected'}.`);
        await loadAdminRecords();
    } catch (err) {
        setError(error, err.message);
    }
});
$('#productUpdateForm').addEventListener('submit', async event => {
    event.preventDefault();
    const form = event.currentTarget;
    const key = $('#adminKeyInput').value || sessionStorage.getItem('storeAdminKey') || '';
    const button = $('#updateProductButton');
    const productId = $('#adminProductSelect').value;
    setError($('#productUpdateError'));
    if (!productId) return setError($('#productUpdateError'), 'Select a Salesforce product first.');
    setBusy(button, true, 'Updating…');
    try {
        await api(`/api/admin/products/${encodeURIComponent(productId)}`, {
            method: 'PATCH',
            headers: { 'x-admin-key': key },
            body: JSON.stringify({
                product: {
                    unitPrice: Number(form.elements.unitPrice.value),
                    availableQuantity: Number(form.elements.availableQuantity.value),
                    reorderLevel: Number(form.elements.reorderLevel.value),
                    active: form.elements.active.value === 'true'
                }
            })
        });
        sessionStorage.setItem('storeAdminKey', key);
        await refreshCatalog();
        toast('Product inventory and pricing updated in Salesforce.');
    } catch (error) {
        setError($('#productUpdateError'), error.message);
    } finally {
        setBusy(button, false, 'Update product');
    }
});
document.querySelectorAll('[data-close]').forEach(button => button.addEventListener('click', () => {
    const dialog = $('#' + button.dataset.close);
    if (dialog.id === 'customerLoginModal' && dialog.classList.contains('login-required') && !state.customerProfile) return;
    dialog.close();
}));
$('#customerLoginModal').addEventListener('cancel', event => {
    if ($('#customerLoginModal').classList.contains('login-required') && !state.customerProfile) event.preventDefault();
});

$('#checkoutForm').addEventListener('submit', async event => {
    event.preventDefault();
    const form = event.currentTarget;
    const button = $('#placeOrderButton');
    const error = $('#checkoutError');
    setError(error);
    const items = serializeCart();
    if (items.length < 1) {
        setError(error, 'Add at least one product to your bag before placing the order.');
        return;
    }
    setBusy(button, true, 'Sending order…');
    try {
        state.requestId = state.requestId || crypto.randomUUID();
        const submittedEmail = String(form.elements.email.value || '').trim().toLowerCase();
        const result = await api('/api/orders', {
            method: 'POST',
            body: JSON.stringify({ clientRequestId: state.requestId, customer: formData(form), items })
        });
        form.reset();
        state.requestId = null;
        state.cart.clear();
        $('#checkoutModal').close();
        renderCart();
        scheduleCartSave();
        showOrderResult(result);
        await refreshCatalog();
        if (state.customerProfile && state.customerProfile.email.toLowerCase() === submittedEmail) {
            await loadCustomerOrders();
        }
    } catch (err) { setError(error, err.message); }
    finally { setBusy(button, false, 'Place order'); }
});

$('#connectSalesforceButton').addEventListener('click', async () => {
    setError($('#adminError'));
    const key = $('#adminKeyInput').value;
    if (!key) return setError($('#adminError'), 'Enter the website admin key first.');
    sessionStorage.setItem('storeAdminKey', key);
    try {
        const result = await api('/api/salesforce/connect', { method: 'POST', headers: { 'x-admin-key': key } });
        location.assign(result.authorizeUrl);
    } catch (error) { setError($('#adminError'), error.message); }
});

$('#disconnectSalesforceButton').addEventListener('click', async () => {
    try {
        const key = $('#adminKeyInput').value;
        await api('/api/salesforce/disconnect', { method: 'POST', headers: { 'x-admin-key': key } });
        sessionStorage.setItem('storeAdminKey', key);
        state.status = await api('/api/status');
        renderConnection();
        await refreshCatalog();
        toast('Salesforce disconnected.');
    } catch (error) { setError($('#adminError'), error.message); }
});

$('#productForm').addEventListener('submit', async event => {
    event.preventDefault();
    const form = event.currentTarget;
    const key = $('#adminKeyInput').value;
    const button = $('#saveProductButton');
    setError($('#productError'));
    setBusy(button, true, 'Saving product…');
    const values = formData(form);
    try {
        await api('/api/admin/products', {
            method: 'POST', headers: { 'x-admin-key': key },
            body: JSON.stringify({ product: { name: values.name, productCode: values.productCode, unitPrice: Number(values.unitPrice), availableQuantity: Number(values.availableQuantity), reorderLevel: Number(values.reorderLevel), description: values.description } })
        });
        sessionStorage.setItem('storeAdminKey', key);
        form.reset();
        await refreshCatalog();
        toast('Product saved to Salesforce.');
    } catch (error) { setError($('#productError'), error.message); }
    finally { setBusy(button, false, 'Save product'); }
});

async function initialize() {
    setCustomerLoginGate(true);
    showCustomerAuthView('sign-in');
    recordPageView();
    try {
        await refreshCatalog();
        let session = null;
        try { session = await api('/api/customer-login/profile'); }
        catch { await restoreGuestCart(); }
        if (session?.profile) {
            applyCustomerProfile(session.profile);
            try { await restoreCustomerProgress(session.profile); }
            catch { toast('Your account is signed in, but the saved cart could not be restored.'); }
            await loadCustomerOrders();
            setCustomerLoginGate(false);
        }
        const query = new URLSearchParams(location.search);
        if (query.has('connected')) {
            history.replaceState({}, '', '/');
            toast('Salesforce is connected. Live products are loading.');
        }
    } catch (error) {
        $('#catalogStatus').textContent = 'The catalog could not be loaded.';
        toast(error.message);
    }
}

initialize();
