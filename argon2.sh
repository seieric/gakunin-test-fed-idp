#!/bin/sh
echo -n $1 | argon2 $(openssl rand -base64 16) -id -m 16 -t 4 -p 4 -e
