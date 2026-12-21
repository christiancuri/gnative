import GRDB

/// Migrations of `mail.sqlite`. Brand-new schema (no migration from the Rust app).
///
/// Conventions: dates are Unix milliseconds; Gmail ids are TEXT, unique only within an account;
/// big tables have an integer `pk` (FTS uses `messages.pk` as rowid); everything hangs off
/// `accounts` with ON DELETE CASCADE. `message_labels` has no FK to `labels` (history can cite a
/// label `labels.list` has not returned yet). `thread_labels` is derived and rebuilt by the store.
enum Schema {
    static func makeMigrator() -> DatabaseMigrator {
        var migrator = DatabaseMigrator()
        migrator.registerMigration("v1") { db in
            try db.execute(sql: core)
            try db.execute(sql: blobsAndDrafts)
            try db.execute(sql: journalAndSearch)
            try db.execute(sql: contacts)
            try db.execute(sql: extras)
        }
        return migrator
    }

    private static let core = """
    CREATE TABLE accounts (
        id         TEXT    PRIMARY KEY,
        email      TEXT    NOT NULL COLLATE NOCASE UNIQUE,
        name       TEXT    NOT NULL,
        position   INTEGER NOT NULL DEFAULT 0,
        created_at INTEGER NOT NULL
    );

    CREATE TABLE sync_state (
        account_id TEXT PRIMARY KEY REFERENCES accounts(id) ON DELETE CASCADE,
        history_id INTEGER,
        updated_at INTEGER NOT NULL
    );

    CREATE TABLE labels (
        account_id              TEXT NOT NULL REFERENCES accounts(id) ON DELETE CASCADE,
        id                      TEXT NOT NULL,
        name                    TEXT NOT NULL,
        kind                    TEXT NOT NULL CHECK (kind IN ('system', 'user')),
        color_background        TEXT,
        color_text              TEXT,
        list_visibility         TEXT NOT NULL DEFAULT 'show'
                                     CHECK (list_visibility IN ('show', 'show_if_unread', 'hide')),
        message_list_visibility TEXT NOT NULL DEFAULT 'show'
                                     CHECK (message_list_visibility IN ('show', 'hide')),
        PRIMARY KEY (account_id, id)
    ) WITHOUT ROWID;

    CREATE TABLE filters (
        account_id    TEXT NOT NULL REFERENCES accounts(id) ON DELETE CASCADE,
        id            TEXT NOT NULL,
        criteria_json TEXT NOT NULL,
        action_json   TEXT NOT NULL,
        PRIMARY KEY (account_id, id)
    ) WITHOUT ROWID;

    CREATE TABLE mailbox_pages (
        account_id      TEXT NOT NULL REFERENCES accounts(id) ON DELETE CASCADE,
        label_id        TEXT NOT NULL,
        next_page_token TEXT,
        updated_at      INTEGER NOT NULL,
        PRIMARY KEY (account_id, label_id)
    ) WITHOUT ROWID;

    CREATE TABLE threads (
        pk                INTEGER PRIMARY KEY,
        account_id        TEXT    NOT NULL REFERENCES accounts(id) ON DELETE CASCADE,
        id                TEXT    NOT NULL,
        history_id        INTEGER,
        subject           TEXT    NOT NULL DEFAULT '',
        snippet           TEXT    NOT NULL DEFAULT '',
        first_date        INTEGER NOT NULL DEFAULT 0,
        last_date         INTEGER NOT NULL DEFAULT 0,
        message_count     INTEGER NOT NULL DEFAULT 0,
        participants_json TEXT    NOT NULL DEFAULT '[]',
        has_attachments   INTEGER NOT NULL DEFAULT 0,
        UNIQUE (account_id, id)
    );
    CREATE INDEX threads_by_date ON threads (account_id, last_date DESC, pk DESC);

    CREATE TABLE messages (
        pk              INTEGER PRIMARY KEY,
        account_id      TEXT    NOT NULL REFERENCES accounts(id) ON DELETE CASCADE,
        id              TEXT    NOT NULL,
        thread_pk       INTEGER NOT NULL REFERENCES threads(pk) ON DELETE CASCADE,
        internal_date   INTEGER NOT NULL,
        history_id      INTEGER,
        size_estimate   INTEGER NOT NULL DEFAULT 0,
        snippet         TEXT    NOT NULL DEFAULT '',
        subject         TEXT    NOT NULL DEFAULT '',
        from_name       TEXT,
        from_email      TEXT,
        to_json         TEXT    NOT NULL DEFAULT '[]',
        cc_json         TEXT    NOT NULL DEFAULT '[]',
        bcc_json        TEXT    NOT NULL DEFAULT '[]',
        reply_to_json   TEXT    NOT NULL DEFAULT '[]',
        date_header     INTEGER,
        rfc_message_id  TEXT,
        in_reply_to     TEXT,
        references_json TEXT    NOT NULL DEFAULT '[]',
        list_id         TEXT,
        UNIQUE (account_id, id)
    );
    CREATE INDEX messages_by_thread ON messages (thread_pk, internal_date, pk);
    CREATE INDEX messages_by_date ON messages (account_id, internal_date DESC, pk DESC);
    CREATE INDEX messages_by_rfc_id ON messages (account_id, rfc_message_id) WHERE rfc_message_id IS NOT NULL;

    CREATE TABLE message_labels (
        message_pk    INTEGER NOT NULL REFERENCES messages(pk) ON DELETE CASCADE,
        label_id      TEXT    NOT NULL,
        account_id    TEXT    NOT NULL,
        internal_date INTEGER NOT NULL,
        PRIMARY KEY (message_pk, label_id)
    ) WITHOUT ROWID;
    CREATE INDEX message_labels_list ON message_labels (account_id, label_id, internal_date DESC, message_pk DESC);

    CREATE TABLE thread_labels (
        thread_pk     INTEGER NOT NULL REFERENCES threads(pk) ON DELETE CASCADE,
        label_id      TEXT    NOT NULL,
        account_id    TEXT    NOT NULL,
        last_date     INTEGER NOT NULL,
        message_count INTEGER NOT NULL,
        unread_count  INTEGER NOT NULL,
        PRIMARY KEY (thread_pk, label_id)
    ) WITHOUT ROWID;
    CREATE INDEX thread_labels_list ON thread_labels (account_id, label_id, last_date DESC, thread_pk DESC);
    CREATE INDEX thread_labels_label ON thread_labels (label_id, last_date DESC, thread_pk DESC);
    CREATE INDEX thread_labels_unread ON thread_labels (account_id, label_id, unread_count) WHERE unread_count > 0;
    """

    private static let blobsAndDrafts = """
    -- Blob cache on disk (LRU by size). The file is named after `id` (never reused: AUTOINCREMENT).
    -- `last_access` is a logical tick, not a clock.
    CREATE TABLE blobs (
        id          INTEGER PRIMARY KEY AUTOINCREMENT,
        key         TEXT    NOT NULL UNIQUE,
        size        INTEGER NOT NULL,
        last_access INTEGER NOT NULL,
        created_at  INTEGER NOT NULL
    );
    CREATE INDEX blobs_lru ON blobs (last_access, id);

    -- Every deleted blob (eviction, removal or cascade) leaves its id here; the file is unlinked after commit.
    CREATE TABLE blob_trash (id INTEGER PRIMARY KEY);
    CREATE TRIGGER blobs_to_trash AFTER DELETE ON blobs
    BEGIN
        INSERT OR IGNORE INTO blob_trash (id) VALUES (old.id);
    END;

    CREATE TABLE bodies (
        message_pk INTEGER NOT NULL REFERENCES messages(pk) ON DELETE CASCADE,
        format     TEXT    NOT NULL CHECK (format IN ('full', 'raw')),
        blob_id    INTEGER NOT NULL REFERENCES blobs(id) ON DELETE CASCADE,
        size       INTEGER NOT NULL,
        fetched_at INTEGER NOT NULL,
        PRIMARY KEY (message_pk, format)
    );
    CREATE INDEX bodies_by_blob ON bodies (blob_id);
    CREATE TRIGGER bodies_drop_blob AFTER DELETE ON bodies
    BEGIN
        DELETE FROM blobs WHERE id = old.blob_id;
    END;

    CREATE TABLE attachments (
        pk            INTEGER PRIMARY KEY,
        message_pk    INTEGER NOT NULL REFERENCES messages(pk) ON DELETE CASCADE,
        part_id       TEXT    NOT NULL,
        attachment_id TEXT,
        filename      TEXT    NOT NULL DEFAULT '',
        mime_type     TEXT    NOT NULL DEFAULT 'application/octet-stream',
        size          INTEGER NOT NULL DEFAULT 0,
        content_id    TEXT,
        inline        INTEGER NOT NULL DEFAULT 0,
        blob_id       INTEGER REFERENCES blobs(id) ON DELETE SET NULL,
        UNIQUE (message_pk, part_id)
    );
    CREATE INDEX attachments_by_blob ON attachments (blob_id);
    CREATE TRIGGER attachments_drop_blob AFTER DELETE ON attachments WHEN old.blob_id IS NOT NULL
    BEGIN
        DELETE FROM blobs WHERE id = old.blob_id;
    END;

    -- Drafts keep the body in the row (the blob cache is disposable, a draft is not).
    CREATE TABLE drafts (
        account_id TEXT    NOT NULL REFERENCES accounts(id) ON DELETE CASCADE,
        id         TEXT    NOT NULL,
        remote_id  TEXT,
        message_id TEXT,
        thread_id  TEXT,
        subject    TEXT    NOT NULL DEFAULT '',
        to_json    TEXT    NOT NULL DEFAULT '[]',
        cc_json    TEXT    NOT NULL DEFAULT '[]',
        bcc_json   TEXT    NOT NULL DEFAULT '[]',
        body_html  TEXT    NOT NULL DEFAULT '',
        sync_state TEXT    NOT NULL DEFAULT 'local_only' CHECK (sync_state IN ('local_only', 'synced', 'dirty')),
        discarded  INTEGER NOT NULL DEFAULT 0,
        updated_at INTEGER NOT NULL,
        PRIMARY KEY (account_id, id)
    ) WITHOUT ROWID;
    CREATE INDEX drafts_by_update ON drafts (account_id, updated_at DESC);

    CREATE TABLE sends (
        id                INTEGER PRIMARY KEY AUTOINCREMENT,
        account_id        TEXT    NOT NULL REFERENCES accounts(id) ON DELETE CASCADE,
        draft_id          TEXT    NOT NULL,
        message_id_header TEXT    NOT NULL,
        token             TEXT    NOT NULL,
        mime              BLOB    NOT NULL,
        thread_id         TEXT,
        state             TEXT    NOT NULL CHECK (state IN ('pending', 'sending', 'sent', 'failed', 'cancelled')),
        attempts          INTEGER NOT NULL DEFAULT 0,
        uncertain         INTEGER NOT NULL DEFAULT 0,
        send_at           INTEGER NOT NULL,
        last_error        TEXT,
        sent_message_id   TEXT,
        sent_thread_id    TEXT,
        first_attempt_at  INTEGER,
        created_at        INTEGER NOT NULL,
        updated_at        INTEGER NOT NULL
    );
    CREATE INDEX sends_by_state ON sends (account_id, state, id);
    """

    private static let journalAndSearch = """
    CREATE TABLE operations (
        id            INTEGER PRIMARY KEY AUTOINCREMENT,
        account_id    TEXT    NOT NULL REFERENCES accounts(id) ON DELETE CASCADE,
        kind          TEXT    NOT NULL,
        changes_json  TEXT    NOT NULL,
        status        TEXT    NOT NULL CHECK (status IN ('pending', 'in_flight', 'applied', 'reverted', 'cancelled')),
        attempts      INTEGER NOT NULL DEFAULT 0,
        last_error    TEXT,
        inverse_of    INTEGER REFERENCES operations(id) ON DELETE SET NULL,
        undone        INTEGER NOT NULL DEFAULT 0,
        created_at    INTEGER NOT NULL,
        updated_at    INTEGER NOT NULL
    );
    CREATE INDEX operations_queue ON operations (account_id, status, id);

    -- Whole words, case and accent insensitive. Columns are the contract with GNSearch.
    CREATE VIRTUAL TABLE messages_fts USING fts5 (
        subject, sender, recipients, snippet, body,
        tokenize = 'unicode61 remove_diacritics 2'
    );
    -- Trigrams for CJK (no spaces between words). Only messages containing CJK characters go here.
    CREATE VIRTUAL TABLE messages_trigram USING fts5 (
        subject, sender, recipients, snippet, body,
        tokenize = 'trigram'
    );
    CREATE TRIGGER messages_drop_search AFTER DELETE ON messages
    BEGIN
        DELETE FROM messages_fts WHERE rowid = old.pk;
        DELETE FROM messages_trigram WHERE rowid = old.pk;
    END;
    """

    private static let contacts = """
    CREATE TABLE contacts (
        pk            INTEGER PRIMARY KEY,
        account_id    TEXT NOT NULL REFERENCES accounts(id) ON DELETE CASCADE,
        source        TEXT NOT NULL CHECK (source IN ('contacts', 'other_contacts', 'directory')),
        resource_name TEXT NOT NULL,
        display_name  TEXT,
        given_name    TEXT,
        family_name   TEXT,
        photo_url     TEXT,
        UNIQUE (account_id, source, resource_name)
    );
    CREATE TABLE contact_emails (
        contact_pk INTEGER NOT NULL REFERENCES contacts(pk) ON DELETE CASCADE,
        account_id TEXT    NOT NULL,
        email      TEXT    NOT NULL COLLATE NOCASE,
        PRIMARY KEY (contact_pk, email)
    ) WITHOUT ROWID;
    CREATE INDEX contact_emails_by_email ON contact_emails (account_id, email);
    CREATE TABLE contact_sync (
        account_id TEXT    NOT NULL REFERENCES accounts(id) ON DELETE CASCADE,
        source     TEXT    NOT NULL,
        sync_token TEXT,
        synced_at  INTEGER NOT NULL,
        PRIMARY KEY (account_id, source)
    ) WITHOUT ROWID;
    CREATE TABLE sent_recipients (
        account_id TEXT    NOT NULL REFERENCES accounts(id) ON DELETE CASCADE,
        email      TEXT    NOT NULL COLLATE NOCASE,
        name       TEXT,
        count      INTEGER NOT NULL,
        last_sent  INTEGER NOT NULL,
        PRIMARY KEY (account_id, email)
    ) WITHOUT ROWID;
    CREATE TABLE contact_blocklist (
        account_id TEXT NOT NULL REFERENCES accounts(id) ON DELETE CASCADE,
        email      TEXT NOT NULL COLLATE NOCASE,
        PRIMARY KEY (account_id, email)
    ) WITHOUT ROWID;
    """

    private static let extras = """
    CREATE TABLE snoozes (
        account_id          TEXT    NOT NULL REFERENCES accounts(id) ON DELETE CASCADE,
        thread_id           TEXT    NOT NULL,
        until_at            INTEGER NOT NULL,
        created_at          INTEGER NOT NULL,
        restore_labels_json TEXT    NOT NULL,
        operation_id        INTEGER,
        remote_label_id     TEXT,
        PRIMARY KEY (account_id, thread_id)
    ) WITHOUT ROWID;
    CREATE INDEX snoozes_by_time ON snoozes (account_id, until_at);

    CREATE TABLE pins (
        account_id TEXT    NOT NULL REFERENCES accounts(id) ON DELETE CASCADE,
        thread_id  TEXT    NOT NULL,
        pinned_at  INTEGER NOT NULL,
        PRIMARY KEY (account_id, thread_id)
    ) WITHOUT ROWID;

    CREATE TABLE scheduled (
        account_id TEXT    NOT NULL REFERENCES accounts(id) ON DELETE CASCADE,
        draft_id   TEXT    NOT NULL,
        send_at    INTEGER NOT NULL,
        created_at INTEGER NOT NULL,
        send_id    INTEGER,
        late       INTEGER NOT NULL DEFAULT 0,
        PRIMARY KEY (account_id, draft_id)
    ) WITHOUT ROWID;
    CREATE INDEX scheduled_by_time ON scheduled (account_id, send_at);

    CREATE TABLE templates (
        id        TEXT    NOT NULL PRIMARY KEY,
        name      TEXT    NOT NULL,
        subject   TEXT,
        body_html TEXT    NOT NULL DEFAULT '',
        to_json   TEXT    NOT NULL DEFAULT '[]',
        cc_json   TEXT    NOT NULL DEFAULT '[]',
        bcc_json  TEXT    NOT NULL DEFAULT '[]',
        position  INTEGER NOT NULL DEFAULT 0
    ) WITHOUT ROWID;
    CREATE INDEX templates_by_position ON templates (position, id);

    CREATE TABLE signatures (
        id        TEXT    NOT NULL PRIMARY KEY,
        name      TEXT    NOT NULL,
        body_html TEXT    NOT NULL DEFAULT '',
        position  INTEGER NOT NULL DEFAULT 0
    ) WITHOUT ROWID;
    CREATE INDEX signatures_by_position ON signatures (position, id);

    CREATE TABLE signature_assignments (
        account_id     TEXT NOT NULL REFERENCES accounts(id) ON DELETE CASCADE,
        address        TEXT NOT NULL COLLATE NOCASE,
        new_message_id TEXT,
        reply_id       TEXT,
        PRIMARY KEY (account_id, address)
    ) WITHOUT ROWID;
    """
}
