<?php
/** Session-scoped website support chat. Product and order data are not modified. */
require_once __DIR__ . '/includes/functions.php';
require_once __DIR__ . '/includes/chat-support.php';
header('Content-Type: application/json; charset=utf-8');
header('Cache-Control: no-store, private');
header('X-Content-Type-Options: nosniff');

function chat_json(int $code, array $payload): void {
    http_response_code($code);
    echo json_encode($payload, JSON_UNESCAPED_UNICODE);
    exit;
}
if (!in_array($_SERVER['REQUEST_METHOD'] ?? '', ['GET','POST'], true)) {
    header('Allow: GET, POST');
    chat_json(405, ['error' => 'İcazə verilməyən sorğu']);
}
try {
    $db = db();
    chat_schema($db);
    if (empty($_SESSION['support_chat_id']) || !preg_match('/^[a-f0-9]{32}$/', (string)$_SESSION['support_chat_id'])) {
        $_SESSION['support_chat_id'] = bin2hex(random_bytes(16));
    }
    $thread = $_SESSION['support_chat_id'];
    if ($_SERVER['REQUEST_METHOD'] === 'GET') {
        // Welcome each new conversation once; no Telegram notification is sent.
        $welcome = 'Salam! 🌸 Zərif Dünya-ya xoş gəlmisiniz! Sizə məhsul seçimi, ölçülər və sifarişlə bağlı kömək edə bilərik. Sualınızı bura yazın, sizə cavab verək. 💗';
        $stmt = $db->prepare("INSERT INTO support_chat_messages(thread_id, sender, body, created_at)
            SELECT ?, 'admin', ?, datetime('now')
            WHERE NOT EXISTS (SELECT 1 FROM support_chat_messages WHERE thread_id = ?)");
        $stmt->execute([$thread, $welcome, $thread]);
        $stmt = $db->prepare('SELECT id, sender, body, created_at FROM support_chat_messages WHERE thread_id = ? ORDER BY id DESC LIMIT 100');
        $stmt->execute([$thread]);
        chat_json(200, ['messages' => array_reverse($stmt->fetchAll(PDO::FETCH_ASSOC))]);
    }
    csrf_check();
    $body = trim((string)($_POST['message'] ?? ''));
    if ($body === '' || strlen($body) > 4000) {
        chat_json(422, ['error' => 'Mesaj 1–1000 simvol olmalıdır.']);
    }
    $stmt = $db->prepare("SELECT COUNT(*) FROM support_chat_messages WHERE thread_id=? AND sender='visitor' AND created_at >= datetime('now', '-1 minute')");
    $stmt->execute([$thread]);
    if ((int)$stmt->fetchColumn() >= 5) chat_json(429, ['error' => 'Bir az sonra yenidən yazın.']);
    $stmt = $db->prepare("INSERT INTO support_chat_messages (thread_id, sender, body, created_at) VALUES (?, 'visitor', ?, datetime('now'))");
    $stmt->execute([$thread, $body]);
    $messageId = (int)$db->lastInsertId();
    $sent = chat_telegram('sendMessage', [
        'chat_id' => getenv('TELEGRAM_CHAT_ID') ?: '',
        'text' => "🛍 Zərif Dünya — yeni çat mesajı\nSöhbət: " . substr($thread, 0, 8) . "\n\n" . $body,
        'reply_markup' => ['inline_keyboard' => [[['text' => '✍️ Cavab yaz', 'callback_data' => 'reply:' . $messageId]]]]
    ]);
    // Map the original Telegram post to this visitor's thread too.
    // Channel administrators can reply directly to the original post.
    if (is_array($sent) && isset($sent['message_id'])) {
        $save = $db->prepare('INSERT OR REPLACE INTO support_chat_prompts(telegram_message_id,telegram_chat_id,thread_id) VALUES (?,?,?)');
        $save->execute([(int)$sent['message_id'], (string)(getenv('TELEGRAM_CHAT_ID') ?: ''), $thread]);
    }
    chat_json(200, ['ok' => true, 'telegram_sent' => $sent !== null]);
} catch (Throwable $e) {
    error_log('Site chat: ' . $e->getMessage());
    chat_json(500, ['error' => 'Xəta baş verdi. Yenidən yoxlayın.']);
}
