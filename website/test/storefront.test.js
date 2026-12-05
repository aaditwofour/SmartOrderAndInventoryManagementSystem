const test = require('node:test');
const assert = require('node:assert/strict');
const fs = require('node:fs');
const os = require('node:os');
const path = require('node:path');
const crypto = require('node:crypto');

const { EventEmitter } = require('node:events');
const { createStoreApp } = require('../server');

const ADMIN_KEY = 'test-admin-key-very-secret';
const ID_SECRET = '0123456789abcdef0123456789abcdef0123456789abcdef';
const ORIGIN = 'http://localhost:4173';

function makeTempDir() {
    return fs.mkdtempSync(path.join(os.tmpdir(), 'ff-store-test-'));
}

function jsonResponse(body, status = 200) {
    return {
        ok: status >= 200 && status < 300,
        status,
        statusText: status === 200 ? 'OK' : 'Error',
        async text() {
            return body === null ? '' : JSON.stringify(body);
        },
        async json() {
            return body;
        }
    };
}

function createMockSalesforceState() {
    const partner1 = { Id: 'a05000000000001AAA', Name: 'Northside Tech', Active__c: true, Discount_Code__c: 'NORTH10', Discount_Percent__c: 10, Approval_Status__c: 'Not Required' };
    const partner2 = { Id: 'a05000000000002AAA', Name: 'ValueHub', Active__c: true, Discount_Code__c: 'VALUE50', Discount_Percent__c: 50, Approval_Status__c: 'Approved' };
    const partners = [partner1, partner2];
    const invoices = [];
    const products = [
        {
            Id: 'a01000000000001AAA',
            Name: 'Headphones',
            Product_Code__c: 'HDR-001',
            Description__c: 'Studio headphones',
            Unit_Price__c: 2500,
            Available_Quantity__c: 10,
            Reorder_Level__c: 3,
            Active__c: true,
            Low_Stock__c: false,
            Partner__c: partner1.Id
        },
        {
            Id: 'a01000000000002AAA',
            Name: 'Keyboard',
            Product_Code__c: 'KEY-001',
            Description__c: 'Mechanical keyboard',
            Unit_Price__c: 1500,
            Available_Quantity__c: 6,
            Reorder_Level__c: 2,
            Active__c: true,
            Low_Stock__c: false,
            Partner__c: partner2.Id
        }
    ];
    const partnerOffers = [
        { Id: 'a09000000000001AAA', Partner__c: partner1.Id, Partner__r: { Name: partner1.Name, Active__c: true, Discount_Code__c: partner1.Discount_Code__c, Discount_Percent__c: partner1.Discount_Percent__c, Approval_Status__c: partner1.Approval_Status__c }, Product__c: products[0].Id, Product__r: { Name: products[0].Name, Active__c: true }, Selling_Price__c: 2500, Available_Stock__c: 5, Is_Active__c: true },
        { Id: 'a09000000000002AAA', Partner__c: partner2.Id, Partner__r: { Name: partner2.Name, Active__c: true, Discount_Code__c: partner2.Discount_Code__c, Discount_Percent__c: partner2.Discount_Percent__c, Approval_Status__c: partner2.Approval_Status__c }, Product__c: products[1].Id, Product__r: { Name: products[1].Name, Active__c: true }, Selling_Price__c: 1500, Available_Stock__c: 6, Is_Active__c: true }
    ];
    const customers = [];
    const contacts = [];
    const accounts = [];
    const leads = [];
    const opportunities = [];
    const orders = [];
    const orderItems = [];
    const cases = [];
    const analyticsCalls = [];
    const approvalDecisions = [];
    const pendingWorkItems = [];

    async function fetchImpl(url, options = {}) {
        const parsed = new URL(url);
        const method = (options.method || 'GET').toUpperCase();
        const body = options.body ? JSON.parse(options.body) : null;

        if (parsed.pathname.endsWith('/services/apexrest/website/analytics/visit') && method === 'POST') {
            analyticsCalls.push(body);
            return jsonResponse({ sessions: 1, pageViews: analyticsCalls.length, repeatVisitor: false });
        }

        if (parsed.pathname.endsWith('/services/apexrest/marketplace/orders') && method === 'POST') {
            const customer = customers.find(c => c.Id === body.customerId);
            const discountPartner = partners.find(p => p.Discount_Code__c === body.discountCode);
            let total = 0;
            for (const item of body.items) {
                if (!item.partnerProductId) {
                    const product = products.find(row => row.Id === item.productId && row.Active__c === true);
                    if (!product || Number(product.Available_Quantity__c || 0) < item.quantity) return jsonResponse({ error: 'store inventory unavailable' }, 409);
                    product.Available_Quantity__c -= item.quantity;
                    total += product.Unit_Price__c * item.quantity;
                    continue;
                }
                const offer = partnerOffers.find(row => row.Id === item.partnerProductId && row.Product__c === item.productId);
                if (!offer || offer.Available_Stock__c < item.quantity) return jsonResponse({ error: 'offer unavailable' }, 409);
                offer.Available_Stock__c -= item.quantity;
                total += offer.Selling_Price__c * item.quantity;
            }
            total *= 1 - Number(discountPartner?.Discount_Percent__c || 0) / 100;
            const order = { Id: `a0200000000000${orders.length + 1}AAA`, Name: `SO-000${orders.length + 1}`, Website_Order_ID__c: body.requestKey, Customer__c: customer?.Id, CustomerEmail: customer?.Email__c || '', Order_Status__c: 'Processing', Approval_Status__c: 'Not Required', Order_Total__c: total, Discount_Code__c: body.discountCode, Sync_Status__c: 'Not Synced' };
            orders.push(order);
            return jsonResponse({ orderId: order.Id, orderNumber: order.Name, status: order.Order_Status__c, approvalStatus: order.Approval_Status__c, total, invoiceStatus: order.Sync_Status__c });
        }

        if (parsed.pathname.endsWith('/services/apexrest/assistant/lookup') && method === 'GET') {
            const lookupType = parsed.searchParams.get('lookupType');
            const lookupValue = parsed.searchParams.get('lookupValue');
            const email = parsed.searchParams.get('customerEmail');
            if (lookupType === 'ORDER_DETAILS') {
                const match = orders.find(o => o.Name === lookupValue && (!email || o.CustomerEmail === email));
                return jsonResponse({
                    resultText: match
                        ? `${match.Name}: ${match.Order_Status__c}, approval ${match.Approval_Status__c}, total ${match.Order_Total__c}.`
                        : 'No matching order was found or the order is not visible to you.'
                });
            }
            return jsonResponse({ resultText: 'Headphones (HDR-001): price 2500.00; 10 available.' });
        }

        if (parsed.pathname.endsWith('/process/approvals/') && method === 'POST') {
            const reqItem = body.requests[0];
            approvalDecisions.push(reqItem);
            const workItem = pendingWorkItems.find(item => item.Id === reqItem.contextId);
            const partner = partners.find(item => item.Id === workItem?.ProcessInstance.TargetObjectId);
            if (partner) {
                partner.Approval_Status__c = reqItem.actionType === 'Approve' ? 'Approved' : 'Rejected';
                pendingWorkItems.splice(pendingWorkItems.indexOf(workItem), 1);
            } else {
                const target = orders.find(o => o.Id === workItem?.ProcessInstance.TargetObjectId);
                if (target) {
                    target.Approval_Status__c = reqItem.actionType === 'Approve' ? 'Approved' : 'Rejected';
                    target.Order_Status__c = reqItem.actionType === 'Approve' ? 'Processing' : 'Rejected';
                }
            }
            return jsonResponse([{ success: true }]);
        }

        if (parsed.pathname.endsWith('/query')) {
            const soql = parsed.searchParams.get('q') || '';
            if (soql.includes('FROM Product__c')) {
                const inMatch = soql.match(/WHERE Id IN \(([^)]+)\)/);
                if (inMatch) {
                    const ids = new Set(inMatch[1].split(',').map(s => s.trim().replace(/^'|'$/g, '')));
                    return jsonResponse({ done: true, records: products.filter(p => ids.has(p.Id)) });
                }
                return jsonResponse({ done: true, records: products });
            }
            if (soql.includes('FROM Partner_Product__c')) {
                const match = soql.match(/WHERE Product__c IN \(([^)]+)\)/);
                const ids = match ? new Set(match[1].split(',').map(s => s.trim().replace(/^'|'$/g, ''))) : null;
                const records = partnerOffers.filter(offer => !ids || ids.has(offer.Product__c))
                    .filter(offer => !soql.includes('Is_Active__c = true') || (offer.Is_Active__c && offer.Available_Stock__c > 0 && offer.Partner__r.Active__c && offer.Product__r.Active__c));
                return jsonResponse({ done: true, records });
            }
            if (soql.includes('FROM Partner__c')) {
                const idMatch = soql.match(/WHERE Id = '([^']+)'/);
                const codeMatch = soql.match(/Discount_Code__c = '([^']+)'/);
                const pendingOnly = soql.includes("Approval_Status__c = 'Pending'");
                const matches = partners.filter(p => (!idMatch || p.Id === idMatch[1])
                    && (!codeMatch || p.Discount_Code__c === codeMatch[1])
                    && (!pendingOnly || p.Approval_Status__c === 'Pending'));
                return jsonResponse({ done: true, records: matches });
            }
            if (soql.includes('FROM Invoice__c')) return jsonResponse({ done: true, records: invoices });
            if (soql.includes('FROM Customer__c')) {
                const emailMatch = soql.match(/Email__c = '([^']+)'/);
                const matches = customers.filter(c => !emailMatch || c.Email__c === emailMatch[1]);
                return jsonResponse({ done: true, records: matches });
            }
            if (soql.includes('FROM Contact')) {
                const emailMatch = soql.match(/Email = '([^']+)'/);
                const matches = contacts.filter(c => !emailMatch || c.Email === emailMatch[1]);
                return jsonResponse({ done: true, records: matches });
            }
            if (soql.includes('FROM Account')) {
                const extMatch = soql.match(/Website_Business_ID__c = '([^']+)'/);
                const matches = accounts.filter(a => !extMatch || a.Website_Business_ID__c === extMatch[1]);
                return jsonResponse({ done: true, records: matches });
            }
            if (soql.includes('FROM Lead')) {
                return jsonResponse({ done: true, records: leads });
            }
            if (soql.includes('FROM Opportunity')) {
                return jsonResponse({ done: true, records: opportunities });
            }
            if (soql.includes('FROM ProcessInstanceWorkitem')) {
                const targetMatch = soql.match(/TargetObjectId = '([^']+)'/);
                const matches = pendingWorkItems.filter(item => !targetMatch || item.ProcessInstance.TargetObjectId === targetMatch[1]);
                return jsonResponse({ done: true, records: matches });
            }
            if (soql.includes('FROM Sales_Order__c')) {
                const idMatch = soql.match(/WHERE Id = '([^']+)'/);
                const custMatch = soql.match(/WHERE Customer__c = '([^']+)'/);
                let filtered = orders;
                if (idMatch) filtered = orders.filter(o => o.Id === idMatch[1]);
                if (custMatch) filtered = orders.filter(o => o.Customer__c === custMatch[1]);
                return jsonResponse({
                    done: true,
                    records: filtered.map(o => ({
                        ...o,
                        Order_Items__r: {
                            records: orderItems.filter(i => i.OrderId === o.Id)
                        }
                    }))
                });
            }
        }

        if (parsed.pathname.includes('/sobjects/Account/Website_Business_ID__c/') && method === 'PATCH') {
            const extId = decodeURIComponent(parsed.pathname.split('/').pop());
            let acc = accounts.find(a => a.Website_Business_ID__c === extId);
            if (!acc) {
                acc = { Id: `00100000000000${accounts.length + 1}AAA`, Website_Business_ID__c: extId, ...body };
                accounts.push(acc);
            }
            return jsonResponse({ id: acc.Id, success: true });
        }

        if (parsed.pathname.endsWith('/sobjects/Contact/') && method === 'POST') {
            const contact = { Id: `00300000000000${contacts.length + 1}AAA`, ...body };
            contacts.push(contact);
            return jsonResponse({ id: contact.Id, success: true });
        }

        if (parsed.pathname.endsWith('/sobjects/Partner__c/') && method === 'POST') {
            const partner = {
                Id: `a0500000000000${partners.length + 1}AAA`,
                Approval_Status__c: Number(body.Discount_Percent__c) > 40 ? 'Pending' : 'Not Required',
                ...body
            };
            partners.push(partner);
            partner.Active__c = true;
            if (partner.Approval_Status__c === 'Pending') {
                pendingWorkItems.push({
                    Id: `04i00000000000${pendingWorkItems.length + 1}AAA`,
                    ProcessInstance: { TargetObjectId: partner.Id }
                });
            }
            return jsonResponse({ id: partner.Id, success: true });
        }

        if (parsed.pathname.endsWith('/sobjects/Partner_Product__c/') && method === 'POST') {
            const partner = partners.find(row => row.Id === body.Partner__c);
            const product = products.find(row => row.Id === body.Product__c);
            const offer = {
                Id: `a0900000000000${partnerOffers.length + 1}AAA`,
                Name: `PPO-${String(partnerOffers.length + 1).padStart(5, '0')}`,
                Partner__r: { Name: partner?.Name, Active__c: partner?.Active__c },
                Product__r: { Name: product?.Name },
                ...body
            };
            partnerOffers.push(offer);
            return jsonResponse({ id: offer.Id, success: true });
        }
        if (parsed.pathname.includes('/sobjects/Partner_Product__c/') && method === 'PATCH') {
            const id = parsed.pathname.split('/').pop();
            const offer = partnerOffers.find(row => row.Id === id);
            if (offer) Object.assign(offer, body);
            return jsonResponse(null, 204);
        }

        if (parsed.pathname.includes('/sobjects/Contact/') && method === 'PATCH') {
            const id = parsed.pathname.split('/').pop();
            const contact = contacts.find(c => c.Id === id);
            if (contact) Object.assign(contact, body);
            return jsonResponse(null, 204);
        }

        if (parsed.pathname.endsWith('/sobjects/Customer__c/') && method === 'POST') {
            const customer = { Id: `a0000000000000${customers.length + 1}AAA`, Saved_Cart__c: null, ...body };
            customers.push(customer);
            return jsonResponse({ id: customer.Id, success: true });
        }

        if (parsed.pathname.includes('/sobjects/Customer__c/') && method === 'PATCH') {
            const id = parsed.pathname.split('/').pop();
            const customer = customers.find(c => c.Id === id);
            if (customer) Object.assign(customer, body);
            return jsonResponse(null, 204);
        }

        if (parsed.pathname.endsWith('/sobjects/Lead/') && method === 'POST') {
            const lead = { Id: `00Q00000000000${leads.length + 1}AAA`, ...body };
            leads.push(lead);
            return jsonResponse({ id: lead.Id, success: true });
        }

        if (parsed.pathname.endsWith('/sobjects/Opportunity/') && method === 'POST') {
            const opp = { Id: `00600000000000${opportunities.length + 1}AAA`, ...body };
            opportunities.push(opp);
            return jsonResponse({ id: opp.Id, success: true });
        }

        if (parsed.pathname.includes('/sobjects/Sales_Order__c/Website_Order_ID__c/') && method === 'PATCH') {
            const extId = decodeURIComponent(parsed.pathname.split('/').pop());
            let order = orders.find(o => o.Website_Order_ID__c === extId);
            if (!order) {
                const cust = customers.find(c => c.Id === body.Customer__c);
                order = {
                    Id: `a0200000000000${orders.length + 1}AAA`,
                    Name: `SO-000${orders.length + 1}`,
                    Website_Order_ID__c: extId,
                    CustomerEmail: cust?.Email__c || '',
                    Customer__r: { Name: cust?.Name || 'Buyer' },
                    Sync_Status__c: 'Not Synced',
                    Approval_Status__c: 'Not Required',
                    Order_Total__c: 0,
                    ...body
                };
                orders.push(order);
            } else {
                Object.assign(order, body);
            }
            return jsonResponse({ id: order.Id, success: true });
        }

        if (parsed.pathname.includes('/sobjects/Order_Item__c/Website_Order_Item_ID__c/') && method === 'PATCH') {
            const extId = decodeURIComponent(parsed.pathname.split('/').pop());
            const order = orders.find(o => o.Website_Order_ID__c === body.Sales_Order__r?.Website_Order_ID__c);
            const prod = products.find(p => p.Id === body.Product__c);
            const discountPct = Number(order?.Discount_Percent__c || 0);
            const lineTotal = Number(prod.Unit_Price__c) * Number(body.Quantity__c);
            const discounted = Math.round(lineTotal * (1 - discountPct / 100) * 100) / 100;
            orderItems.push({
                Id: `a0300000000000${orderItems.length + 1}AAA`,
                OrderId: order.Id,
                Website_Order_Item_ID__c: extId,
                Product__r: { Name: prod.Name },
                Quantity__c: body.Quantity__c,
                Unit_Price__c: prod.Unit_Price__c,
                Line_Total__c: lineTotal,
                Discounted_Line_Total__c: discounted
            });
            order.Order_Total__c = orderItems
                .filter(i => i.OrderId === order.Id)
                .reduce((sum, i) => sum + i.Discounted_Line_Total__c, 0);
            return jsonResponse({ id: `a0300000000000${orderItems.length}AAA`, success: true });
        }

        if (parsed.pathname.includes('/sobjects/Sales_Order__c/') && method === 'PATCH') {
            const id = parsed.pathname.split('/').pop();
            const order = orders.find(o => o.Id === id);
            if (order) {
                Object.assign(order, body);
                if (body.Order_Status__c === 'Submitted') {
                    order.Approval_Status__c = 'Not Required';
                    order.Order_Status__c = 'Processing';
                }
            }
            return jsonResponse(null, 204);
        }

        if (parsed.pathname.includes('/sobjects/Product__c/Website_Product_ID__c/') && method === 'PATCH') {
            const newProd = { Id: `a0100000000000${products.length + 1}AAA`, ...body };
            products.push(newProd);
            return jsonResponse({ id: newProd.Id, success: true });
        }

        if (parsed.pathname.includes('/sobjects/Product__c/') && method === 'PATCH') {
            const id = parsed.pathname.split('/').pop();
            const prod = products.find(p => p.Id === id);
            if (prod) Object.assign(prod, body);
            return jsonResponse(null, 204);
        }

        if (parsed.pathname.endsWith('/sobjects/Case/') && method === 'POST') {
            const c = { id: `50000000000000${cases.length + 1}AAA`, success: true, ...body };
            cases.push(c);
            return jsonResponse({ id: c.id, success: true });
        }

        throw new Error(`Unhandled mock Salesforce request: ${method} ${parsed.pathname}?${parsed.search}`);
    }

    return {
        fetchImpl,
        products,
        partners,
        customers,
        accounts,
        leads,
        opportunities,
        orders,
        cases,
        analyticsCalls,
        approvalDecisions,
        pendingWorkItems,
        partnerOffers
    };
}

function invokeApp(app, pathWithQuery, options = {}) {
    return new Promise((resolve, reject) => {
        const req = new EventEmitter();
        req.method = (options.method || 'GET').toUpperCase();
        req.url = pathWithQuery;
        req.socket = { remoteAddress: options.remoteAddress || '127.0.0.1' };
        req.headers = { host: 'localhost:4173' };
        for (const [key, value] of Object.entries(options.headers || {})) {
            req.headers[key.toLowerCase()] = value;
        }
        req.destroy = () => {};

        const headers = new Map();
        const chunks = [];
        const res = {
            statusCode: 200,
            setHeader(name, value) {
                headers.set(name.toLowerCase(), value);
            },
            writeHead(code, extraHeaders = {}) {
                this.statusCode = code;
                for (const [key, value] of Object.entries(extraHeaders)) {
                    headers.set(key.toLowerCase(), value);
                }
            },
            end(chunk) {
                if (chunk) chunks.push(Buffer.isBuffer(chunk) ? chunk : Buffer.from(String(chunk)));
                const raw = Buffer.concat(chunks).toString('utf8');
                resolve({
                    status: this.statusCode,
                    headers: {
                        get(name) {
                            const val = headers.get(name.toLowerCase());
                            return Array.isArray(val) ? val[0] : (val ?? null);
                        }
                    },
                    async json() {
                        return raw ? JSON.parse(raw) : {};
                    },
                    async text() {
                        return raw;
                    }
                });
            }
        };

        try {
            app.handleRequest(req, res);
            queueMicrotask(() => {
                if (options.body !== undefined) {
                    req.emit('data', Buffer.isBuffer(options.body) ? options.body : Buffer.from(String(options.body)));
                }
                req.emit('end');
            });
        } catch (err) {
            reject(err);
        }
    });
}

async function startTestApp(options = {}) {
    const secretDir = makeTempDir();
    const app = createStoreApp({
        skipDotEnv: true,
        secretDir,
        env: {
            PORT: '4173',
            WEBSITE_ALLOWED_ORIGINS: ORIGIN,
            SF_CLIENT_ID: 'test-client-id',
            SF_CALLBACK_URL: `${ORIGIN}/oauth/callback`,
            WEBSITE_ID_SECRET: ID_SECRET,
            SITE_ADMIN_KEY: ADMIN_KEY,
            STORE_CURRENCY: 'INR',
            ...(options.env || {})
        },
        fetchImpl: options.fetchImpl,
        geminiClient: options.geminiClient ?? null
    });

    if (options.connected !== false) {
        app.tokens.accessToken = 'mock-access-token';
        app.tokens.refreshToken = 'mock-refresh-token';
        app.tokens.instanceUrl = 'https://example.my.salesforce.com';
    }

    return {
        app,
        baseUrl: '',
        request: (reqPath, reqOptions) => invokeApp(app, reqPath, reqOptions),
        secretDir,
        async close() {
            fs.rmSync(secretDir, { recursive: true, force: true });
        }
    };
}

test('preview mode serves seed catalog when Salesforce is disconnected', async () => {
    const ctx = await startTestApp({ connected: false });
    try {
        const statusRes = await ctx.request('/api/status');
        assert.equal(statusRes.status, 200);
        const status = await statusRes.json();
        assert.equal(status.connected, false);
        assert.equal(status.mode, 'preview');

        const prodRes = await ctx.request('/api/products');
        assert.equal(prodRes.status, 200);
        const catalog = await prodRes.json();
        assert.equal(catalog.source, 'demo');
        assert.ok(catalog.products.length > 0);
    } finally {
        await ctx.close();
    }
});

test('global inventory products can be added to checkout and submitted without a partner offer', async () => {
    const sf = createMockSalesforceState();
    const globalProduct = {
        Id: 'a01000000000003AAA', Name: 'Store stock item', Product_Code__c: 'STORE-001', Unit_Price__c: 275,
        Available_Quantity__c: 4, Reorder_Level__c: 1, Active__c: true, Partner__c: null
    };
    sf.products.push(globalProduct);
    const ctx = await startTestApp({ fetchImpl: sf.fetchImpl });
    try {
        const checkout = await ctx.request('/api/orders', {
            method: 'POST',
            headers: { 'Content-Type': 'application/json' },
            body: JSON.stringify({
                clientRequestId: 'global-order-req-123456',
                customer: { name: 'Taylor Buyer', email: 'taylor@example.com' },
                items: [{ productId: globalProduct.Id, partnerProductId: '', quantity: 2 }]
            })
        });
        assert.equal(checkout.status, 201);
        const order = await checkout.json();
        assert.equal(order.inventorySource, 'Global Product Inventory');
        assert.equal(order.total, 550);
        assert.equal(globalProduct.Available_Quantity__c, 2);

        const mixed = await ctx.request('/api/orders', {
            method: 'POST',
            headers: { 'Content-Type': 'application/json' },
            body: JSON.stringify({
                clientRequestId: 'global-mixed-order-123456',
                customer: { name: 'Taylor Buyer', email: 'taylor@example.com' },
                items: [
                    { productId: globalProduct.Id, partnerProductId: '', quantity: 1 },
                    { productId: sf.products[0].Id, partnerProductId: sf.partnerOffers[0].Id, quantity: 1 }
                ]
            })
        });
        assert.equal(mixed.status, 400);
        assert.match((await mixed.json()).error, /checked out separately/i);
    } finally {
        await ctx.close();
    }
});

test('customer registration, password auth, cart persistence, discount validation, checkout, and admin approval work end-to-end', async () => {
    const sf = createMockSalesforceState();
    const ctx = await startTestApp({ fetchImpl: sf.fetchImpl });
    try {
        // 1. Register customer & persist session cookie
        const regRes = await ctx.request('/api/customer-login/register', {
            method: 'POST',
            headers: { 'Content-Type': 'application/json' },
            body: JSON.stringify({
                name: 'Morgan Lee',
                email: 'morgan@example.com',
                phone: '9876543210',
                password: 'StrongPassword#2026'
            })
        });
        assert.equal(regRes.status, 200);
        const cookie = regRes.headers.get('set-cookie').split(';')[0];
        assert.ok(cookie.startsWith('store_customer_session='));

        // 2. Save and retrieve cart
        const putCartRes = await ctx.request('/api/customer-progress', {
            method: 'PUT',
            headers: { 'Content-Type': 'application/json', Cookie: cookie },
            body: JSON.stringify({ cart: [{ productId: sf.products[1].Id, partnerProductId: sf.partnerOffers[1].Id, quantity: 2 }] })
        });
        assert.equal(putCartRes.status, 200);
        const getCartRes = await ctx.request('/api/customer-progress', {
            headers: { Cookie: cookie }
        });
        assert.equal(getCartRes.status, 200);
        const cartData = await getCartRes.json();
        assert.equal(cartData.cart.length, 1);
        assert.equal(cartData.cart[0].quantity, 2);

        // 3. Validate an already-approved partner discount code (orders do not await code approval)
        const valRes = await ctx.request('/api/discounts/validate', {
            method: 'POST',
            headers: { 'Content-Type': 'application/json' },
            body: JSON.stringify({
                discountCode: 'value50',
                items: [{ productId: sf.products[1].Id, partnerProductId: sf.partnerOffers[1].Id, quantity: 2 }]
            })
        });
        assert.equal(valRes.status, 200);
        const valData = await valRes.json();
        assert.equal(valData.discountPercent, 50);
        assert.equal(valData.subtotal, 3000);
        assert.equal(valData.discountAmount, 1500);
        assert.equal(valData.finalTotal, 1500);
        assert.equal(valData.requiresApproval, false);

        // Reject mismatched partner code (NORTH10 on Keyboard owned by VALUE50)
        const badValRes = await ctx.request('/api/discounts/validate', {
            method: 'POST',
            headers: { 'Content-Type': 'application/json' },
            body: JSON.stringify({
                discountCode: 'NORTH10',
                items: [{ productId: sf.products[1].Id, partnerProductId: sf.partnerOffers[1].Id, quantity: 1 }]
            })
        });
        assert.equal(badValRes.status, 400);

        // 4. Business checkout with VALUE50 creates Account, Contact, Lead, Opportunity, and processes the order
        const orderRes = await ctx.request('/api/orders', {
            method: 'POST',
            headers: { 'Content-Type': 'application/json' },
            body: JSON.stringify({
                clientRequestId: 'order-req-1234567890',
                customer: {
                    name: 'Morgan Lee',
                    email: 'morgan@example.com',
                    phone: '9876543210',
                    customerType: 'Business',
                    businessName: 'Northstar Studio',
                    discountCode: 'VALUE50'
                },
                items: [{ productId: sf.products[1].Id, partnerProductId: sf.partnerOffers[1].Id, quantity: 2 }]
            })
        });
        assert.equal(orderRes.status, 201);
        const orderData = await orderRes.json();
        assert.equal(orderData.approvalStatus, 'Not Required');
        assert.equal(orderData.status, 'Processing');
        assert.equal(orderData.total, 1500);
        assert.equal(sf.accounts.length, 1);
        assert.equal(sf.leads.length, 1);
        assert.equal(sf.opportunities.length, 1);

        // 5. Verified customer order lookup & history
        const histRes = await ctx.request('/api/customer-orders', {
            headers: { Cookie: cookie }
        });
        assert.equal(histRes.status, 200);
        const hist = await histRes.json();
        assert.equal(hist.orders.length, 1);
        assert.equal(hist.orders[0].discountCode, 'VALUE50');

        const orderBotRes = await ctx.request('/api/assistant/order', {
            method: 'POST',
            headers: { 'Content-Type': 'application/json', Cookie: cookie },
            body: JSON.stringify({ question: 'Where is order SO-0001?' })
        });
        assert.equal(orderBotRes.status, 200);
        const orderBot = await orderBotRes.json();
        assert.match(orderBot.answer, /SO-0001/);

        // 6. Store Admin rejects unauthenticated calls, reads dashboard, and updates product stock
        const unauthAdmin = await ctx.request('/api/admin/orders');
        assert.equal(unauthAdmin.status, 401);

        const adminOrdersRes = await ctx.request('/api/admin/orders', {
            headers: { 'x-admin-key': ADMIN_KEY }
        });
        assert.equal(adminOrdersRes.status, 200);
        const adminOrders = await adminOrdersRes.json();
        assert.equal(adminOrders.metrics.awaitingApproval, 0);

        const restockRes = await ctx.request(`/api/admin/products/${sf.products[1].Id}`, {
            method: 'PATCH',
            headers: { 'Content-Type': 'application/json', 'x-admin-key': ADMIN_KEY },
            body: JSON.stringify({ product: { availableQuantity: 25, unitPrice: 1650 } })
        });
        assert.equal(restockRes.status, 200);
        assert.equal(sf.products[1].Available_Quantity__c, 25);
        assert.equal(sf.products[1].Unit_Price__c, 1650);

        // 7. Sign out and verify password login works
        const logoutRes = await ctx.request('/api/customer-login/logout', {
            method: 'POST',
            headers: { Cookie: cookie }
        });
        assert.equal(logoutRes.status, 200);

        const signInRes = await ctx.request('/api/customer-login/password', {
            method: 'POST',
            headers: { 'Content-Type': 'application/json' },
            body: JSON.stringify({ email: 'morgan@example.com', password: 'StrongPassword#2026' })
        });
        assert.equal(signInRes.status, 200);
    } finally {
        await ctx.close();
    }
});

test('AI chat falls back to live Salesforce data on Gemini 503, and support cases & analytics enforce origin checks', async () => {
    const sf = createMockSalesforceState();
    const failingGemini = {
        getGenerativeModel() {
            return {
                startChat() {
                    return {
                        async sendMessage() {
                            const err = new Error('Model overloaded');
                            err.status = 503;
                            throw err;
                        }
                    };
                }
            };
        }
    };

    const ctx = await startTestApp({ fetchImpl: sf.fetchImpl, geminiClient: failingGemini });
    try {
        const chatRes = await ctx.request('/api/chat', {
            method: 'POST',
            headers: { 'Content-Type': 'application/json' },
            body: JSON.stringify({ message: 'What is the price and stock of 2 Headphones?' })
        });
        assert.equal(chatRes.status, 200);
        const chatData = await chatRes.json();
        assert.equal(chatData.source, 'salesforce-fallback');
        assert.match(chatData.answer, /Headphones \(HDR-001\)/);
        assert.match(chatData.answer, /5,000/);

        // Disallowed origin is rejected for support cases and analytics
        const badCase = await ctx.request('/api/cases', {
            method: 'POST',
            headers: { 'Content-Type': 'application/json', Origin: 'https://untrusted.example' },
            body: JSON.stringify({ subject: 'Broken item', description: 'My headphones arrived damaged in transit.' })
        });
        assert.equal(badCase.status, 403);

        // Allowed origin creates Salesforce Case
        const goodCase = await ctx.request('/api/cases', {
            method: 'POST',
            headers: { 'Content-Type': 'application/json', Origin: ORIGIN },
            body: JSON.stringify({
                subject: 'Headphones warranty question',
                description: 'Could you please confirm the warranty period for HDR-001?',
                name: 'Riley',
                email: 'riley@example.com'
            })
        });
        assert.equal(goodCase.status, 201);
        const caseData = await goodCase.json();
        assert.ok(caseData.caseId.startsWith('500'));

        // Page view analytics hashes identifiers with HMAC-SHA256 before sending to Salesforce
        const pvRes = await ctx.request('/api/analytics/page-view', {
            method: 'POST',
            headers: { 'Content-Type': 'application/json', Origin: ORIGIN },
            body: JSON.stringify({
                visitorId: crypto.randomUUID(),
                sessionId: crypto.randomUUID(),
                pageViewId: crypto.randomUUID(),
                path: '/#catalog'
            })
        });
        assert.equal(pvRes.status, 200);
        assert.equal(sf.analyticsCalls.length, 1);
        assert.match(sf.analyticsCalls[0].visitorKey, /^[a-f0-9]{64}$/);
    } finally {
        await ctx.close();
    }
});

test('store admin reads Salesforce workspaces and creates unique partner discounts', async () => {
    const sf = createMockSalesforceState();
    const ctx = await startTestApp({ fetchImpl: sf.fetchImpl });
    const headers = { 'x-admin-key': ADMIN_KEY };
    try {
        const unauthorized = await ctx.request('/api/admin/records?view=partners');
        assert.equal(unauthorized.status, 401);

        for (const view of ['customers', 'partners', 'invoices', 'inventory', 'analytics']) {
            const response = await ctx.request(`/api/admin/records?view=${view}`, { headers });
            assert.equal(response.status, 200, `${view} view should load`);
            assert.equal((await response.json()).view, view);
        }

        const created = await ctx.request('/api/admin/partners', {
            method: 'POST', headers: { ...headers, 'Content-Type': 'application/json' },
            body: JSON.stringify({ name: 'Demo Partner', discountCode: 'demo-50', discountPercent: 50 })
        });
        assert.equal(created.status, 201);
        const createdPartner = await created.json();
        assert.equal(createdPartner.discountCode, 'DEMO-50');
        assert.equal(createdPartner.approvalStatus, 'Pending');
        assert.equal(sf.partners.at(-1).Discount_Percent__c, 50);
        sf.partnerOffers.push({ Id: 'a09000000000003AAA', Partner__c: createdPartner.id, Partner__r: { Name: createdPartner.name, Active__c: true, Discount_Code__c: 'DEMO-50', Discount_Percent__c: 50, Approval_Status__c: 'Pending' }, Product__c: sf.products[0].Id, Product__r: { Name: sf.products[0].Name, Active__c: true }, Selling_Price__c: 2500, Available_Stock__c: 5, Is_Active__c: true });

        const blockedValidation = await ctx.request('/api/discounts/validate', {
            method: 'POST',
            headers: { 'Content-Type': 'application/json' },
            body: JSON.stringify({ discountCode: 'DEMO-50', items: [{ productId: sf.products[0].Id, partnerProductId: 'a09000000000003AAA', quantity: 1 }] })
        });
        assert.equal(blockedValidation.status, 409);
        assert.match((await blockedValidation.json()).error, /waiting for approval/);

        const partnerView = await ctx.request('/api/admin/records?view=partners', { headers });
        const partnerRows = await partnerView.json();
        assert.equal(partnerRows.records.find(partner => partner.Id === createdPartner.id).approvalWorkItemAvailable, true);
        const partnerDecision = await ctx.request(`/api/admin/partners/${createdPartner.id}/decision`, {
            method: 'POST',
            headers: { ...headers, 'Content-Type': 'application/json' },
            body: JSON.stringify({ decision: 'Approve' })
        });
        assert.equal(partnerDecision.status, 200);
        assert.equal((await partnerDecision.json()).approvalStatus, 'Approved');
        sf.products[0].Partner__c = createdPartner.id;
        sf.partnerOffers[2].Partner__r.Approval_Status__c = 'Approved';
        const approvedValidation = await ctx.request('/api/discounts/validate', {
            method: 'POST',
            headers: { 'Content-Type': 'application/json' },
            body: JSON.stringify({ discountCode: 'DEMO-50', items: [{ productId: sf.products[0].Id, partnerProductId: 'a09000000000003AAA', quantity: 1 }] })
        });
        assert.equal(approvedValidation.status, 200);
        assert.equal((await approvedValidation.json()).requiresApproval, false);
        assert.equal(sf.approvalDecisions.length, 1);

        const savedOffer = await ctx.request('/api/admin/partner-products', {
            method: 'POST', headers: { ...headers, 'Content-Type': 'application/json' },
            body: JSON.stringify({ partnerId: createdPartner.id, productId: sf.products[0].Id, sellingPrice: 2200, availableStock: 6, reorderLevel: 2, partnerSku: 'DEMO-001', active: true })
        });
        assert.equal(savedOffer.status, 201);
        assert.equal(sf.partnerOffers.at(-1).Reorder_Level__c, 2);

        const inactivePartner = sf.partners[0];
        inactivePartner.Active__c = false;
        const inactiveOffer = await ctx.request('/api/admin/partner-products', {
            method: 'POST', headers: { ...headers, 'Content-Type': 'application/json' },
            body: JSON.stringify({ partnerId: inactivePartner.Id, productId: sf.products[0].Id, sellingPrice: 20, availableStock: 1, active: true })
        });
        assert.equal(inactiveOffer.status, 409);
        inactivePartner.Active__c = true;

        const duplicate = await ctx.request('/api/admin/partners', {
            method: 'POST', headers: { ...headers, 'Content-Type': 'application/json' },
            body: JSON.stringify({ name: 'Duplicate', discountCode: 'DEMO-50', discountPercent: 20 })
        });
        assert.equal(duplicate.status, 409);
    } finally {
        await ctx.close();
    }
});
