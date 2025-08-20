serve:
	lighttpd -D -f ./lighttpd.conf

db:
	-rm users.db
	sqlite3 < schema.sql

clean:
	-rm -frfr .cache/*
