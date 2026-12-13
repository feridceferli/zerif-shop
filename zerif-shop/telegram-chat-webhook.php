<?php
/** Telegram webhook: channel posts, group messages, and verified callbacks. */
require_once __DIR__ . '/includes/functions.php';
require_once __DIR__ . '/includes/chat-support.php';
header('Content-Type: application/json; charset=utf-8');
header('Cache-Control: no-store');
if (($_SERVER['REQUEST_METHOD'] ?? '') !== 'POST') { http_response_code(405); exit; }
$token = getenv('TELEGRAM_BOT_TOKEN') ?: '';
$secret = getenv('TELEGRAM_WEBHOOK_SECRET') ?: ($token ? hash('sha256', $token . ':zerif-support-webhook') : '');
$provided = $_SERVER['HTTP_X_TELEGRAM_BOT_API_SECRET_TOKEN'] ?? '';
if ($secret === '' || !hash_equals($secret, $provided)) { http_response_code(403); exit; }
$chatId = (string)(getenv('TELEGRAM_CHAT_ID') ?: '');
if ($chatId === '') { http_response_code(503); exit; }
function chat_is_operator(string $userId, string $chatId): bool {
    if ($userId === '' || !ctype_digit($userId)) return false;
    $member = chat_telegram('getChatMember', ['chat_id'=>$chatId, 'user_id'=>(int)$userId]);
    return is_array($member) && in_array($member['status'] ?? '', ['creator','administrator'], true);
}
$update = json_decode(file_get_contents('php://input'), true);
if (!is_array($update) || !isset($update['update_id'])) { http_response_code(400); exit; }
try {
    $db = db();
    chat_schema($db);
    // Avoid processing the same Telegram delivery twice.
    $db->prepare('INSERT OR IGNORE INTO support_chat_updates(update_id) VALUES (?)')->execute([(int)$update['update_id']]);
    if ($db->query('SELECT changes()')->fetchColumn() == 0) { echo '{"ok":true}'; exit; }
    $callback = $update['callback_query'] ?? null;
    if (is_array($callback)) {
        $from = (string)($callback['from']['id'] ?? '');
        $target = (string)($callback['message']['chat']['id'] ?? '');
        $data = (string)($callback['data'] ?? '');
        if ($target !== $chatId || !chat_is_operator($from, $chatId) || !preg_match('/^reply:([0-9]+)$/', $data, $matches)) {
            chat_telegram('answerCallbackQuery', ['callback_query_id'=>$callback['id'],'text'=>'İcazə yoxdur','show_alert'=>true]);
        } else {
            $stmt = $db->prepare("SELECT thread_id FROM support_chat_messages WHERE id=? AND sender='visitor'");
            $stmt->execute([(int)$matches[1]]);
            $thread = $stmt->fetchColumn();
            if ($thread) {
                $prompt = chat_telegram('sendMessage', [
                    'chat_id'=>$chatId,
                    'text'=>'✍️ Müştəriyə cavabı BU mesaja Reply edərək yazın. Söhbət: ' . substr($thread, 0, 8),
                    // Channels cannot use force_reply like ordinary private chats.
                ]);
                if (isset($prompt['message_id'])) {
                    $stmt = $db->prepare('INSERT OR REPLACE INTO support_chat_prompts(telegram_message_id,telegram_chat_id,thread_id) VALUES (?,?,?)');
                    $stmt->execute([(int)$prompt['message_id'],$chatId,$thread]);
                }
            }
            chat_telegram('answerCallbackQuery', ['callback_query_id'=>$callback['id'],'text'=>$thread ? 'Cavab mesajını göndərin' : 'Söhbət tapılmadı']);
        }
    }
    // Channel posts are delivered as channel_post, not message, and have
    // no individual from.id. Only channel administrators can publish posts.
    $isChannelPost = isset($update['channel_post']);
    $message = $isChannelPost ? $update['channel_post'] : ($update['message'] ?? null);
    $authorized = $isChannelPost
        ? (($message['chat']['type'] ?? '') === 'channel')
        : chat_is_operator((string)($message['from']['id'] ?? ''), $chatId);
    if (is_array($message)
        && (string)($message['chat']['id'] ?? '') === $chatId
        && $authorized
        && isset($message['reply_to_message']['message_id'])
        && isset($message['text'])) {
        $promptId = (int)$message['reply_to_message']['message_id'];
        $stmt = $db->prepare('SELECT thread_id FROM support_chat_prompts WHERE telegram_message_id=? AND telegram_chat_id=?');
        $stmt->execute([$promptId,$chatId]);
        $thread = $stmt->fetchColumn();
        $body = trim((string)$message['text']);
        if ($thread && $body !== '' && strlen($body) <= 8000) {
            $db->prepare("INSERT INTO support_chat_messages(thread_id,sender,body,created_at) VALUES (?,'admin',?,datetime('now'))")
                ->execute([$thread,$body]);
            chat_telegram('sendMessage', ['chat_id'=>$chatId, 'text'=>'✅ Cavab sayt çatına göndərildi.']);
        }
    }
    echo '{"ok":true}';
} catch (Throwable $e) {
    error_log('Telegram chat webhook: ' . $e->getMessage());
    http_response_code(500);
    echo '{"ok":false}';
}
