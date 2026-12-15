SHELL := /bin/bash

KERNEL_OUT ?= ../linux-kirin9000c-lts/out/6.18

.PHONY: help install arm disarm status collect

help:
	@echo "kirin9000c-boot-harness — One-shot safe boot & headless capture toolkit"
	@echo ""
	@echo "Targets:"
	@echo "  make install [KERNEL_OUT=path]   Install kernel & harness (unarmed)"
	@echo "  make arm     [KERNEL_OUT=path]   Install & arm ONE-SHOT test boot"
	@echo "  make disarm                      Clear one-shot flag"
	@echo "  make status                      Show FAT32 grubenv & installed kernels"
	@echo "  make collect                     Inspect /var/log/kirin-mainline/ & pstore"

install:
	@sudo ./bin/kirin-boot-harness install "$(KERNEL_OUT)"

arm:
	@sudo ./bin/kirin-boot-harness arm "$(KERNEL_OUT)"

disarm:
	@sudo ./bin/kirin-boot-harness disarm

status:
	@./bin/kirin-boot-harness status

collect:
	@./bin/kirin-boot-harness collect
