<?php
/** Notify the shop operator when a visitor arrives, at most once per browser/day. */
require_once __DIR__ . '/includes/functions.php';
require_once __DIR__ . '/includes/chat-support.php';
header('Content-Type: application/json; charset=utf-8');
header('Cache-Control: no-store, private');
header('X-Content-Type-Options: nosniff');

function visit_response(int $status, array $payload): void {
    http_response_code($status);
    echo json_encode($payload, JSON_UNESCAPED_UNICODE);
    exit;
}
if (($_SERVER['REQUEST_METHOD'] ?? '') !== 'POST') {
    header('Allow: POST');
    visit_response(405, ['ok' => false]);
}
csrf_check();

$last = (int)($_SESSION['visit_notified_at'] ?? 0);
if ($last > time() - 86400) {
    visit_response(200, ['ok' => true, 'already_notified' => true]);
}
// Protect the Telegram channel from mass alerts by limiting the total rate.
// No visitor IP, user-agent, or personal identifiers are stored or transmitted.
try {
    $db = db();
    $db->exec("CREATE TABLE IF NOT EXISTS visitor_notification_limits (
        id INTEGER PRIMARY KEY CHECK (id=1),
        window_started INTEGER NOT NULL,
        count INTEGER NOT NULL DEFAULT 0
    )");
    $now = time();
    $db->exec('BEGIN IMMEDIATE');
    $db->prepare('INSERT OR IGNORE INTO visitor_notification_limits(id,window_started,count) VALUES (1,?,0)')
       ->execute([$now]);
    $db->prepare('UPDATE visitor_notification_limits SET window_started=?,count=0 WHERE id=1 AND window_started<?')
       ->execute([$now,$now-3600]);
    $row = $db->query('SELECT count FROM visitor_notification_limits WHERE id=1')->fetch(PDO::FETCH_ASSOC);
    if ((int)$row['count'] >= 120) {
        $db->commit();
        visit_response(200, ['ok' => true, 'rate_limited' => true]);
    }
    $db->exec('UPDATE visitor_notification_limits SET count=count+1 WHERE id=1');
    $db->commit();
    $sent = chat_telegram('sendMessage', [
        'chat_id' => getenv('TELEGRAM_CHAT_ID') ?: '',
        'text' => "🔔 Zərif Dünya saytına yeni ziyarətçi daxil oldu.\n🕒 " . date('d.m.Y H:i') . " (Bakı vaxtı)"
    ]);
    if ($sent === null) {
        error_log('Visitor notification: Telegram delivery failed');
        visit_response(503, ['ok' => false]);
    }
    $_SESSION['visit_notified_at'] = $now;
    visit_response(200, ['ok' => true]);
} catch (Throwable $e) {
    if (isset($db) && $db->inTransaction()) $db->rollBack();
    error_log('Visitor notification failure: ' . $e->getMessage());
    visit_response(500, ['ok' => false]);
}
