CREATE TABLE `attempts` (
	`id` text PRIMARY KEY NOT NULL,
	`key` text NOT NULL,
	`at` integer NOT NULL
);
--> statement-breakpoint
CREATE INDEX `idx_attempts_key` ON `attempts` (`key`);--> statement-breakpoint
ALTER TABLE `comments` ADD `parent_id` text;--> statement-breakpoint
ALTER TABLE `comments` ADD `media_key` text;--> statement-breakpoint
ALTER TABLE `comments` ADD `media_type` text;--> statement-breakpoint
ALTER TABLE `comments` ADD `media_duration` real;--> statement-breakpoint
ALTER TABLE `uploads` ADD `access` text DEFAULT 'link' NOT NULL;--> statement-breakpoint
ALTER TABLE `uploads` ADD `password_hash` text;--> statement-breakpoint
ALTER TABLE `uploads` ADD `settings` text;--> statement-breakpoint
ALTER TABLE `uploads` ADD `audio_key` text;--> statement-breakpoint
ALTER TABLE `view_events` ADD `viewer_id` text;--> statement-breakpoint
ALTER TABLE `view_events` ADD `viewer_name` text;--> statement-breakpoint
ALTER TABLE `view_events` ADD `viewer_avatar` text;--> statement-breakpoint
ALTER TABLE `view_events` ADD `watched` real;--> statement-breakpoint
ALTER TABLE `view_events` ADD `furthest` real;