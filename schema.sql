CREATE TABLE users (
    id INTEGER PRIMARY KEY AUTOINCREMENT,
    username TEXT UNIQUE NOT NULL,
    email TEXT,
    password TEXT,
    profile_picture BLOB,
    profile_picture_mime TEXT,
    phone TEXT,
    ssh_public_key TEXT
);

--
--
INSERT INTO users
        ( 'username', 'email', 'password')
    VALUES
        ( 'anon', 'anon@anon.anon', '{X-PBKDF2}HMACSHA2+256:AAknwA:Hwm/kOXAcNgEyl+ltfjsxw==:HYToD4qnJWR4C4GicSYnPqVY1bvzftWJKzrtQh/zAj4=' )
;
