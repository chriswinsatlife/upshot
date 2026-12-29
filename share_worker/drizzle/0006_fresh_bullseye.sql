CREATE TABLE `reactions` (
	`id` text PRIMARY KEY NOT NULL,
	`upload_id` text NOT NULL,
	`viewer_id` text NOT NULL,
	`author_name` text NOT NULL,
	`author_avatar` text,
	`emoji` text NOT NULL,
	`timestamp` real NOT NULL,
	`created_at` text DEFAULT (datetime('now')) NOT NULL
);
--> statement-breakpoint
CREATE INDEX `idx_reactions_upload_id` ON `reactions` (`upload_id`);--> statement-breakpoint
ALTER TABLE `uploads` ADD `summary` text;