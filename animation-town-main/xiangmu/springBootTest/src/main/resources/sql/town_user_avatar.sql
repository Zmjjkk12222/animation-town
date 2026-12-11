-- ============================================================
-- 用户头像上传功能：给 town_user 增加 avatar_url 列
-- 幂等：重复执行不会报错
-- ============================================================

USE animation_town;

-- 1. 增加头像图片地址列（varchar(255) 存相对路径 /uploads/avatar/xxx.png）
-- 用 information_schema 判断列是否已存在，保证可重复执行（老库升级幂等）。
SET @has_avatar_url := (
  SELECT COUNT(*) FROM information_schema.COLUMNS
   WHERE TABLE_SCHEMA = DATABASE()
     AND TABLE_NAME = 'town_user'
     AND COLUMN_NAME = 'avatar_url'
);
SET @sql_avatar_url := IF(@has_avatar_url = 0,
  'ALTER TABLE town_user ADD COLUMN avatar_url VARCHAR(255) NOT NULL DEFAULT '''' COMMENT ''头像图片相对路径，空表示未上传'' AFTER avatar',
  'DO 0');
PREPARE stmt_avatar FROM @sql_avatar_url;
EXECUTE stmt_avatar;
DEALLOCATE PREPARE stmt_avatar;
