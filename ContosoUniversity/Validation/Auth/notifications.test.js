const test = require('node:test');
const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const vm = require('node:vm');

function harness(response) {
    const elements = [];
    const cleared = [];
    const calls = [];
    function element(tag) {
        const node = {
            tag, children: [], className: '', textContent: '', attributes: {},
            classList: { add() {}, remove() {} },
            setAttribute(key, value) { this.attributes[key] = value; },
            appendChild(child) { child.parentElement = this; this.children.push(child); },
            querySelector(selector) {
                return this.children.find(child => child.className === selector.slice(1));
            },
            querySelectorAll(selector) {
                return elements.filter(child => child.className.split(' ').includes(selector.slice(1)));
            }
        };
        Object.defineProperty(node, 'innerHTML', { set() { throw new Error('Unescaped HTML assignment'); } });
        elements.push(node);
        return node;
    }
    const document = {
        readyState: 'loading', body: element('body'),
        createElement: element,
        createTextNode(value) { return { textContent: value }; },
        addEventListener() {}
    };
    const window = { location: { pathname: '/Courses', search: '?page=2' } };
    const context = {
        document, window, console, Date, encodeURIComponent,
        fetch(url, options) { calls.push({ url, options }); return Promise.resolve(response); },
        setInterval() { return 7; }, clearInterval(value) { cleared.push(value); },
        setTimeout() {}
    };
    vm.runInNewContext(fs.readFileSync(path.join(__dirname, '../../Scripts/notifications.js'), 'utf8'), context);
    return { system: window.NotificationSystem, calls, cleared, elements, context, element };
}
const settle = () => new Promise(resolve => setImmediate(resolve));

test('expired session stops polling and offers a local sign-in link once', async () => {
    const h = harness({ status: 401, ok: false });
    h.system.init();
    await settle();
    await h.system.checkForNotifications();
    await settle();
    assert.equal(h.system.pollTimer, null);
    assert.deepEqual(h.cleared, [7]);
    assert.equal(h.elements.filter(x => x.tag === 'a').length, 1);
    assert.equal(h.elements.find(x => x.tag === 'a').href,
        '/.auth/login/aad?post_login_redirect_uri=%2FCourses%3Fpage%3D2');
    assert.equal(h.calls[0].options.redirect, 'manual');
});

test('Easy Auth redirects are not parsed as JSON', async () => {
    const h = harness({ status: 0, type: 'opaqueredirect', json() { throw new Error('Must not parse'); } });
    h.system.init();
    await settle();
    assert.equal(h.system.signInNoticeShown, true);
    assert.equal(h.system.pollTimer, null);
});

test('lost Admin authorization stops queue polling', async () => {
    const h = harness({ status: 403, ok: false });
    h.system.init();
    await settle();
    assert.equal(h.system.pollTimer, null);
    assert.equal(h.system.signInNoticeShown, false);
});

test('identity and notification strings render as text, not markup', async () => {
    const notification = {
        Operation: 'CREATE', EntityType: 'Course', Message: '<img src=x onerror=alert(1)>',
        CreatedBy: '<b>Entra display name</b>', CreatedAt: new Date().toISOString()
    };
    const h = harness({ status: 200, ok: true, json: async () => ({ success: true, notifications: [notification] }) });
    h.system.init();
    await settle();
    assert.equal(h.elements.find(x => x.className === 'notification-message').textContent, notification.Message);
    assert.ok(h.elements.find(x => x.className === 'notification-time').textContent.includes(notification.CreatedBy));
});

test('a queued batch above the toast limit cannot loop while dismissals are delayed', () => {
    const h = harness({});
    h.system.createContainer();
    const closed = [];
    h.system.closeNotification = button => closed.push(button);
    for (let i = 0; i < 10; i++) {
        const notification = h.element('div');
        notification.className = 'notification';
        const button = h.element('button');
        button.className = 'notification-close';
        notification.appendChild(button);
        h.system.container.appendChild(notification);
    }
    vm.runInContext('window.NotificationSystem.limitNotifications()', h.context, { timeout: 1000 });
    assert.equal(closed.length, 5);
    assert.equal(new Set(closed).size, 5);
});
