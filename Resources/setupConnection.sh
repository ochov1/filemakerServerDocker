#!/usr/bin/bash

/usr/bin/expect << EOF
# Arguments
# 1 - Primary Server IP
# 2 - Secondary Container IP
# 3 - Admin Console username
# 4 - Admin Console password

spawn fmsadmin wpe add $1 $2 -u $3 -p $4
expect {
    # catch SSL certificate error
    "FileMaker Server cannot verify the SSL certificate, error: 20632 (SSL certificate verification error). Do you want to connect using the unverified certificate? (y/n) " {
        send "y\r"
        exp_continue
    }
    # output results to user
    send_user -- $expect_out(buffer) 
    expect eof
}

sleep 4
EOF
