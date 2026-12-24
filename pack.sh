#!/bin/bash

pushd linux ; tar --exclude='spec' --exclude='base' --exclude='run_tests.sh' --exclude='tessdata' -czhf ../linux.tar.gz . ; popd
pushd linux.riscv ; tar --exclude='spec' --exclude='base' --exclude='run_tests.sh' --exclude='tessdata' -czhf ../linux.riscv.tar.gz . ; popd
pushd pw2 ; tar -czhf ../pw2.tar.gz . ; popd
pushd legacy ; tar -czhf ../legacy.tar.gz . ; popd
pushd kobo ; tar -czhf ../kobo.tar.gz . ; popd
