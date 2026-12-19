</main>
<section class="trust">
    <div class="container trust-grid">
        <div><?= icon('truck', 26) ?><div><strong>Sürətli çatdırılma</strong><span>Bakıda 24 saat ərzində</span></div></div>
        <div><?= icon('box', 26) ?><div><strong>Gizli qablaşdırma</strong><span>Bağlamada ad yazılmır</span></div></div>
        <div><?= icon('refresh', 26) ?><div><strong>14 gün dəyişmə</strong><span>Ölçü uyğun gəlmədisə</span></div></div>
        <div><?= icon('shield', 26) ?><div><strong>Təhlükəsiz ödəniş</strong><span>Qapıda nağd və ya kartla</span></div></div>
    </div>
</section>
<footer class="site-footer">
    <div class="container footer-grid">
        <div>
            <a class="logo" href="<?= url() ?>"><?= e(mb_strtolower_safe(SITE_NAME)) ?></a>
            <p class="muted">Qadın alt paltarı, dəstlər və gecə geyimləri onlayn mağazası.</p>
            <div class="socials">
                <a href="<?= e(INSTAGRAM_URL) ?>" target="_blank" rel="noopener" aria-label="Instagram"><?= icon('insta', 18) ?></a>
                <a href="#supportChatPanel" data-open-support-chat aria-label="Sayt çatını aç">💬</a>
                <a href="https://wa.me/994507607219?s=p" target="_blank" rel="noopener noreferrer" aria-label="WhatsApp ilə əlaqə"><?= icon('whatsapp', 18) ?></a>
                <a href="mailto:<?= e(SITE_EMAIL) ?>" aria-label="E-poçt"><?= icon('mail', 18) ?></a>
            </div>
        </div>
        <div>
            <h4>Kateqoriyalar</h4>
            <?php foreach (categories() as $c): ?>
                <a href="<?= url('shop.php?cat=' . urlencode($c['slug'])) ?>"><?= e($c['name']) ?></a>
            <?php endforeach; ?>
        </div>
        <div>
            <h4>Kömək</h4>
            <a href="<?= url('info.php?p=delivery') ?>">Çatdırılma və ödəniş</a>
            <a href="<?= url('info.php?p=returns') ?>">Qaytarma və dəyişmə</a>
            <a href="<?= url('info.php?p=sizes') ?>">Ölçü cədvəli</a>
            <a href="<?= url('track.php') ?>">Sifarişi izlə</a>
            <a href="<?= url('info.php?p=privacy') ?>">Məxfilik siyasəti</a>
        </div>
        <div>
            <h4>Əlaqə</h4>
            <a href="tel:<?= e(preg_replace('/\s+/', '', SITE_PHONE)) ?>"><?= icon('phone', 16) ?> <?= e(SITE_PHONE) ?></a>
            <a href="https://wa.me/994507607219?s=p" target="_blank" rel="noopener noreferrer"><?= icon('whatsapp', 16) ?> WhatsApp</a>
            <a href="mailto:<?= e(SITE_EMAIL) ?>"><?= icon('mail', 16) ?> <?= e(SITE_EMAIL) ?></a>
            <span><?= icon('pin', 16) ?> <?= e(SITE_ADDRESS) ?></span>
        </div>
    </div>
    <div class="container footer-bottom">
        <span>© <?= date('Y') ?> <?= e(SITE_NAME) ?>. Bütün hüquqlar qorunur.</span>
        <span>Nağd · Kart · Kuryer</span>
    </div>
</footer>
<a class="whatsapp-contact-float" href="https://wa.me/994507607219?s=p" target="_blank" rel="noopener noreferrer" aria-label="WhatsApp ilə əlaqə"><?= icon('whatsapp', 27) ?></a>
<button class="support-chat-launcher" id="supportChatLauncher" type="button" aria-label="Sayt çatını aç" aria-expanded="false" aria-controls="supportChatPanel">💬</button>
<section class="support-chat-panel" id="supportChatPanel" role="dialog" aria-label="Zərif Dünya onlayn çat" data-endpoint="<?= e(url('chat.php')) ?>" data-visit-endpoint="<?= e(url('visitor-notification.php')) ?>" data-csrf="<?= e(csrf_token()) ?>" hidden>
    <div class="support-chat-header"><div><strong>💬 Zərif Dünya</strong><small>Bizə buradan mesaj yaza bilərsiniz</small></div><button type="button" id="supportChatClose" class="support-chat-close" aria-label="Çatı bağla">×</button></div>
    <div class="support-chat-contact" id="supportChatContact"><div>🌸 Salam! Zərif Dünya-ya xoş gəlmisiniz! Bizimlə WhatsApp vasitəsilə də əlaqə saxlaya bilərsiniz.</div><a href="https://wa.me/994507607219?s=p" target="_blank" rel="noopener noreferrer" class="support-chat-whatsapp"><?= icon('whatsapp', 19) ?> WhatsApp-a keç</a></div>
    <div class="support-chat-messages" id="supportChatMessages" role="log" aria-live="polite" aria-relevant="additions"></div>
    <p id="supportChatStatus" class="support-chat-status" role="status">Salam! Sizə necə kömək edə bilərik?</p>
    <form id="supportChatForm" class="support-chat-form"><input id="supportChatInput" name="message" maxlength="1000" required placeholder="Mesajınızı yazın…" aria-label="Mesajınız" autocomplete="off"><button type="submit">Göndər</button></form>
</section>
<div class="modal" id="productShareModal" hidden role="dialog" aria-modal="true" aria-labelledby="productShareTitle">
    <div class="modal-box share-modal-box">
        <button type="button" class="modal-close" data-modal-close aria-label="Bağla"><?= icon('x', 20) ?></button>
        <h3 id="productShareTitle">Məhsulu paylaş</h3>
        <p class="muted" id="productShareStatus" role="status">Linki kopyalayıb mesajda və ya paylaşımda istifadə edin.</p>
        <input id="productShareLink" type="text" readonly aria-label="Məhsul linki">
        <button type="button" class="btn btn-ghost" id="productShareCopy">Linki kopyala</button>
        <a class="btn" id="productShareOpen" href="https://www.instagram.com/" target="_blank" rel="noopener noreferrer">Tətbiqi aç</a>
    </div>
</div>
<script src="<?= url('assets/js/app.js') ?>?v=11"></script>
<script src="<?= url('assets/js/chat.js') ?>?v=4" defer></script>
</body>
</html>
