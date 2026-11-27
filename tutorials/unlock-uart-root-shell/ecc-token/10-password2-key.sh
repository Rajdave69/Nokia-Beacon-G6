#!/bin/sh
if [ -s /configs/debug/ecc_pub.password2.pem ]; then
    cp /configs/debug/ecc_pub.password2.pem /usr/etc/ecc_pub.pem
    chmod 644 /usr/etc/ecc_pub.pem
fi
