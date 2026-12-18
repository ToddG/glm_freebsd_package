.PHONY: help # generate list of targets with descriptions                                                                
help:
	@echo "--------------------------------------------------------------------"
	@echo "glm_freebsd_package: package Gleam apps as FreeBSD packages, "
	@echo "  complete with service scripts."
	@echo ""
	@echo "build and deploy tooling locally:"
	@echo ""
	@echo "  make all"
	@echo "--------------------------------------------------------------------"
	@echo ""
	@grep '^.PHONY: .* #' Makefile | sed 's/\.PHONY: \(.*\) # \(.*\)/\1:\t\t\2/' | expand -t20

LUMO_DIR:=lumo_package

.PHONY: all # clean format check test install manual_test
all: clean format check test install lumo

PKG_NAME := glm_freebsd_package
PKG_VERSION := 1.0.0
PREFIX_DIR := /usr/local
TEMPLATES_DIR := /usr/local/etc/glm_freebsd_package
STAGE_DIR := ./staging
BIN_DIR := $(STAGE_DIR)/bin
PACKAGE_DIR := ./packages
REPO_DIR := /opt/builds

.PHONY: init # intialize once
init:
	sudo mkdir -p ${REPO_DIR}

.PHONY: path # echo env var: PATH
path:
	echo "PATH=${PATH}"

.PHONY: clean # delete build artifacts
clean:
	gleam clean
	rm -rf $(STAGE_DIR)
	rm -rf $(PACKAGE_DIR)
	rm -rf ./priv/example/build
	rm -rf ./priv/example/staging
	rm -rf ./priv/example/packages
	rm -rf $(LUMO_DIR)

.PHONY: format # gleam format
format:
	gleam format

.PHONY: check # gleam check
check:
	gleam check

.PHONY: test # gleam test (builds a package)
test:
	gleam "test"

.PHONY: build # generate a single file using gleescript
build:clean
	gleam build --target erlang

	# generate the single file gleescript.
	# this uses the older way to generate the gleescript.
	# TODO: https://gleam.run/writing-gleam/
	# TODO: once 1.17.0 is available on FreeBSD, then replace this with
	#     ```gleam export escript```
	gleam run -m gleescript -- --out=$(BIN_DIR)

.PHONY: shipment # generate an erlang shipment
shipment:build
	gleam export erlang-shipment

.PHONY: run # gleam run -- --help
run:
	gleam run -- --help

.PHONY: bird # gleam run -m birdie
bird:
	gleam run -m birdie

.PHONY: package # package the packager (who's watching the watchers?)
package:shipment
	./bootstrap.sh $(STAGE_DIR) $(PACKAGE_DIR) $(PKG_VERSION) $(BIN_DIR) $(PREFIX_DIR) $(TEMPLATES_DIR)

.PHONY: publish # publish this package to internal REPO_DIR (/opt/builds)
publish:package
	sudo cp $(PACKAGE_DIR)/$(PKG_NAME)-$(PKG_VERSION).pkg $(REPO_DIR)
	sudo pkg repo $(REPO_DIR)

.PHONY: install # install this package locally
install:publish
	sudo pkg install -y -r glbrepo $(PKG_NAME)-$(PKG_VERSION) || sudo pkg install -y ${REPO_DIR}/$(PKG_NAME)-$(PKG_VERSION).pkg

.PHONY: manual_test # generate example.pkg, then install, run, remove example pkg
manual_test:
	rm -rf ./tmp
	sudo service example stop || true
	cd ./priv/example && gleam export erlang-shipment
	cd ./priv/example && glm_freebsd_package -t $(PWD)/priv/example/priv/custom/templates
	sudo pkg install -y ./priv/example/packages/example-1.0.0.pkg
	sudo service example start
	sudo service example status
	sudo cat /var/log/example.log
	sudo service example stop
	sudo pkg remove -y example

.PHONY: lumo # prep a lumo directory for LLM assistance
lumo:
	if [ -d $(LUMO_DIR) ]; then rm -rf $(LUMO_DIR); fi
	mkdir -p $(LUMO_DIR)
	tar --exclude="$(LUMO_DIR)" --exclude="./staging" --exclude="./build" --exclude=".github/" --exclude=".git/" -cf - . | (cd $(LUMO_DIR) && tar xpf -)
	(cd $(LUMO_DIR) && find . -name "*.gleam" -exec sh -c 'for f; do mv "$$f" "$$f.txt"; done' _ {} +)
