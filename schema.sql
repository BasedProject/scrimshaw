.open users.db

CREATE TABLE users (
    id INTEGER PRIMARY KEY AUTOINCREMENT,
    username TEXT UNIQUE NOT NULL,
    emil TEXT,
    password TEXT
);

--
--
INSERT INTO users
        ( 'username', 'emil', 'password')
    VALUES
        ( 'anon', 'anon@anon.anon', 'passwd' )
;
