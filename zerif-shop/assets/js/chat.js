(function () {
    'use strict';
    var launcher = document.getElementById('supportChatLauncher');
    var panel = document.getElementById('supportChatPanel');
    var list = document.getElementById('supportChatMessages');
    var form = document.getElementById('supportChatForm');
    var input = document.getElementById('supportChatInput');
    var status = document.getElementById('supportChatStatus');
    if (!launcher || !panel || !form) return;
    var endpoint = panel.dataset.endpoint;
    var token = panel.dataset.csrf;
    var opened = false;
    var loading = false;
    function openChat() {
        opened = true;
        panel.hidden = false;
        launcher.setAttribute('aria-expanded', 'true');
        input.focus();
        refresh();
    }
    function closeChat() {
        opened = false;
        panel.hidden = true;
        launcher.setAttribute('aria-expanded', 'false');
    }
    launcher.addEventListener('click', function () { opened ? closeChat() : openChat(); });
    document.getElementById('supportChatClose').addEventListener('click', closeChat);
    document.querySelectorAll('[data-open-support-chat]').forEach(function (btn) {
        btn.addEventListener('click', function (event) { event.preventDefault(); openChat(); });
    });
    function render(messages) {
        var nearBottom = list.scrollHeight - list.scrollTop - list.clientHeight < 85;
        list.textContent = '';
        messages.forEach(function (item) {
            var node = document.createElement('div');
            node.className = 'support-chat-bubble ' + (item.sender === 'admin' ? 'support-chat-admin' : 'support-chat-visitor');
            node.textContent = item.body;
            list.appendChild(node);
        });
        if (nearBottom) list.scrollTop = list.scrollHeight;
    }
    async function refresh() {
        if (!opened || loading) return;
        loading = true;
        try {
            var response = await fetch(endpoint, { credentials: 'same-origin', cache: 'no-store' });
            if (!response.ok) throw new Error('load');
            var result = await response.json();
            render(result.messages || []);
        } catch (err) {
            status.textContent = 'Mesajları yeniləmək mümkün olmadı.';
        } finally { loading = false; }
    }
    form.addEventListener('submit', async function (event) {
        event.preventDefault();
        var message = input.value.trim();
        if (!message || message.length > 1000) return;
        var button = form.querySelector('button[type=submit]');
        button.disabled = true;
        status.textContent = 'Göndərilir…';
        try {
            var body = new URLSearchParams({ csrf: token, message: message });
            var response = await fetch(endpoint, { method: 'POST', body: body, credentials: 'same-origin' });
            var json = await response.json();
            if (!response.ok) throw new Error(json.error || 'Mesaj göndərilmədi.');
            input.value = '';
            status.textContent = json.telegram_sent ? 'Mesajınız göndərildi.' : 'Mesaj yadda saxlandı. Bildiriş hazırda çatdırılmadı.';
            await refresh();
        } catch (err) {
            status.textContent = err.message || 'Bağlantı xətası.';
        } finally { button.disabled = false; }
    });
    // Show the WhatsApp invitation in the chat once per browsing session.
    // Do not reopen it on every page navigation; visitors may close it.
    try {
        if (window.sessionStorage.getItem('zerif_whatsapp_prompt_shown_v1') !== 'yes') {
            window.sessionStorage.setItem('zerif_whatsapp_prompt_shown_v1', 'yes');
            openChat();
        }
    } catch (ignored) {
        // Private browsing may restrict storage; manual chat access remains available.
    }
    // One visitor-arrival alert per browser per 24 hours, separate from chat messages.
    (function notifyVisit() {
        var key = 'zerif_last_visit_alert_v1';
        var now = Date.now();
        try {
            var previous = Number(window.localStorage.getItem(key) || 0);
            if (previous > 0 && now - previous < 86400000) return;
        } catch (ignored) {}
        var visitEndpoint = panel.dataset.visitEndpoint;
        if (!visitEndpoint) return;
        fetch(visitEndpoint, {
            method: 'POST',
            body: new URLSearchParams({csrf:token}),
            credentials:'same-origin'
        }).then(function (response) {
            if (!response.ok) return null;
            return response.json();
        }).then(function (result) {
            if (!result || !result.ok) return;
            try { window.localStorage.setItem(key, String(Date.now())); } catch (ignored) {}
        }).catch(function () {});
    })();
    window.setInterval(function () { if (opened) refresh(); }, 5000);
})();
