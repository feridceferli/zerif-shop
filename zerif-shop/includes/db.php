<?php
require_once __DIR__ . '/../config.php';

function db(): PDO
{
    static $pdo = null;
    if ($pdo) {
        return $pdo;
    }
    $dir = dirname(DB_PATH);
    if (!is_dir($dir)) {
        mkdir($dir, 0775, true);
    }
    $fresh = !file_exists(DB_PATH) || filesize(DB_PATH) === 0;

    $pdo = new PDO('sqlite:' . DB_PATH);
    $pdo->setAttribute(PDO::ATTR_ERRMODE, PDO::ERRMODE_EXCEPTION);
    $pdo->setAttribute(PDO::ATTR_DEFAULT_FETCH_MODE, PDO::FETCH_ASSOC);
    $pdo->exec('PRAGMA foreign_keys = ON');
    $pdo->exec('PRAGMA journal_mode = WAL');

    if ($fresh) {
        require_once __DIR__ . '/install.php';
        install_schema($pdo);
        seed_data($pdo);
    }
    require_once __DIR__ . '/new-collection.php';
    add_new_collection($pdo);
    // Retire incorrect photo samples and imported product records on the
    // persistent Render database. Never delete rows referenced by past orders.
    $pdo->exec("UPDATE products SET is_active = 0 WHERE slug LIKE 'zerif-foto-kolleksiya-2026-%' OR slug LIKE 'ferqli-foto-numune-%' OR slug LIKE 'foto-numune-%' OR slug LIKE 'menbe-%'");
    // Never display a listing without a genuine image. Preserve order references
    // and product records for the admin rather than deleting transactional data.
    $pdo->exec("UPDATE products SET is_active = 0 WHERE image IS NULL OR TRIM(image) = '' OR image LIKE '%placeholder.svg%'");
    require_once __DIR__ . '/distinct-products.php';
    add_distinct_photo_products($pdo);
    require_once __DIR__ . '/perfume-catalog.php';
    ensure_perfume_catalog($pdo);
    try {
        require_once __DIR__ . '/icgeyim-fantasy.php';
        sync_icgeyim_fantasy($pdo);
        require_once __DIR__ . '/icgeyim-other.php';
        sync_icgeyim_other_categories($pdo);
    } catch (Throwable $e) {
        error_log('Catalog sync: ' . $e->getMessage());
    }
    // 20% sportswear campaign. Only active items with real photos are eligible.
    // Keep stronger existing discounts and do not repeatedly discount the same SKU.
    $pdo->exec("UPDATE products SET old_price = price, price = ROUND(price * 0.80, 2)
        WHERE is_active = 1 AND stock > 0 AND price > 0
          AND TRIM(COALESCE(image, '')) <> '' AND image NOT LIKE '%placeholder%'
          AND (name LIKE '%idman%' OR name LIKE '%sport%' OR name LIKE '%fitnes%')
          AND (old_price IS NULL OR old_price <= price)");
    // Fill missing clothing size choices after every catalog import.
    // Keep supplier/admin-provided size lists untouched.
    $pdo->exec("UPDATE products SET sizes = CASE
        WHEN category_id IN (SELECT id FROM categories WHERE slug = 'bustqalterler')
            THEN '70A,70B,70C,75A,75B,75C,75D,80A,80B,80C,80D,85B,85C,85D,90B,90C,90D'
        ELSE 'XS,S,M,L,XL,XXL'
        END
        WHERE is_active = 1 AND (sizes IS NULL OR TRIM(sizes) = '')
        AND category_id IN (SELECT id FROM categories WHERE slug IN
            ('bustqalterler','trusikler','destler','gece-geyimleri','bodi','ev-geyimi','fantaziya-geyimleri'))");
    return $pdo;
}
