<?php
/** Shared SQLite tables and Telegram HTTPS requests for the support chat. */
function chat_schema(PDO $db): void
{
    $db->exec("CREATE TABLE IF NOT EXISTS support_chat_messages (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        thread_id TEXT NOT NULL,
        sender TEXT NOT NULL CHECK(sender IN ('visitor','admin')),
        body TEXT NOT NULL,
        created_at TEXT NOT NULL
    )");
    $db->exec('CREATE INDEX IF NOT EXISTS idx_support_thread ON support_chat_messages(thread_id, id)');
    $db->exec("CREATE TABLE IF NOT EXISTS support_chat_prompts (
        telegram_message_id INTEGER NOT NULL,
        telegram_chat_id TEXT NOT NULL,
        thread_id TEXT NOT NULL,
        created_at TEXT NOT NULL DEFAULT CURRENT_TIMESTAMP,
        PRIMARY KEY(telegram_message_id, telegram_chat_id)
    )");
    $db->exec("CREATE TABLE IF NOT EXISTS support_chat_updates (
        update_id INTEGER PRIMARY KEY
    )");
}
function chat_telegram(string $method, array $data): ?array
{
    $token = getenv('TELEGRAM_BOT_TOKEN') ?: '';
    if ($token === '' || (getenv('TELEGRAM_CHAT_ID') ?: '') === '') return null;
    $ch = curl_init('https://api.telegram.org/bot' . $token . '/' . $method);
    if ($ch === false) return null;
    curl_setopt_array($ch, [
        CURLOPT_POST => true,
        CURLOPT_POSTFIELDS => json_encode($data, JSON_UNESCAPED_UNICODE),
        CURLOPT_HTTPHEADER => ['Content-Type: application/json'],
        CURLOPT_RETURNTRANSFER => true,
        CURLOPT_CONNECTTIMEOUT => 5,
        CURLOPT_TIMEOUT => 10,
        CURLOPT_SSL_VERIFYPEER => true,
        CURLOPT_SSL_VERIFYHOST => 2
    ]);
    $response = curl_exec($ch);
    $status = curl_getinfo($ch, CURLINFO_HTTP_CODE);
    curl_close($ch);
    if ($response === false || $status !== 200) {
        error_log('Telegram support API failed: ' . $method . ' status=' . $status);
        return null;
    }
    $json = json_decode($response, true);
    return is_array($json) && !empty($json['ok']) ? ($json['result'] ?? []) : null;
}
