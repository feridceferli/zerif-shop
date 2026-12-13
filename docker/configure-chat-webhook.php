<?php
// Invoked at container startup. Never prints bot credentials.
$token = getenv('TELEGRAM_BOT_TOKEN') ?: '';
$chat = getenv('TELEGRAM_CHAT_ID') ?: '';
if (!$token || !$chat) {
    fwrite(STDERR, "Support chat: Telegram configuration missing; webhook not installed.\n");
    exit(0);
}
$host = getenv('SUPPORT_CHAT_WEBHOOK_URL') ?: 'https://zerif-shop.onrender.com/telegram-chat-webhook.php';
if (!str_starts_with($host, 'https://')) exit(1);
$secret = getenv('TELEGRAM_WEBHOOK_SECRET') ?: hash('sha256', $token . ':zerif-support-webhook');
$payload = json_encode([
    'url' => $host,
    'secret_token' => $secret,
    'allowed_updates' => ['message', 'channel_post', 'callback_query'],
    'drop_pending_updates' => false
], JSON_UNESCAPED_SLASHES);
$ch = curl_init('https://api.telegram.org/bot' . $token . '/setWebhook');
curl_setopt_array($ch, [
    CURLOPT_POST => true,
    CURLOPT_POSTFIELDS => $payload,
    CURLOPT_HTTPHEADER => ['Content-Type: application/json'],
    CURLOPT_RETURNTRANSFER => true,
    CURLOPT_CONNECTTIMEOUT => 5,
    CURLOPT_TIMEOUT => 12
]);
$response = curl_exec($ch);
$code = curl_getinfo($ch, CURLINFO_HTTP_CODE);
curl_close($ch);
$result = $response ? json_decode($response, true) : null;
if ($code !== 200 || empty($result['ok'])) {
    fwrite(STDERR, "Support chat: Telegram webhook registration failed.\n");
    exit(1);
}
fwrite(STDOUT, "Support chat: Telegram webhook registered.\n");
