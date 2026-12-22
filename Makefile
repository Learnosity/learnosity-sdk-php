ARGS_PHPUNIT ?=

DOCKER := $(if $(LRN_SDK_NO_DOCKER),,$(shell which docker))
DOCKER_COMPOSE := docker compose

# PHP Evolution
# The only list of supported PHP versions; everything else is derived from it.
# The lowest must match the lower bound of `require.php` in composer.json (see check-php-versions).
SUPPORTED_PHP_VERSIONS = 8.2 8.3 8.4 8.5
PHP_VERSION ?= $(lastword ${SUPPORTED_PHP_VERSIONS})
export PHP_VERSION
DEBIAN_VERSION-7.1 = buster
DEBIAN_VERSION-7.2 = buster
DEBIAN_VERSION-7.3 = bullseye
DEBIAN_VERSION-7.4 = bullseye
DEBIAN_VERSION-8.0 = bullseye
DEBIAN_VERSION-def = bookworm
DEBIAN_VERSION ?= $(or $(DEBIAN_VERSION-$(PHP_VERSION)),$(DEBIAN_VERSION-def))
COMPOSER_VERSION-7.1 = 2.2
COMPOSER_VERSION-def = 2.11.4
COMPOSER_VERSION ?= $(or $(COMPOSER_VERSION-$(PHP_VERSION)),$(COMPOSER_VERSION-def))
export DEBIAN_VERSION COMPOSER_VERSION

# Lint and tests run in a php:<PHP_VERSION>-cli container unless LRN_SDK_NO_DOCKER is set
PHP_CLI_IMAGE = learnosity-sdk-php-cli:$(PHP_VERSION)
RUN_PHP = $(if $(DOCKER),$(DOCKER) run --rm -u "$$(id -u):$$(id -g)" -e COMPOSER_HOME=/tmp/composer -v "$(CURDIR)":/app -w /app $(PHP_CLI_IMAGE))
PHP_CLI_IMAGE_DEP = $(if $(DOCKER),php-cli-image)
REPORTS_DIR = reports

TARGETS = all build devbuild prodbuild \
	quickstart check-quickstart install-vendor \
	dist dist-test dist-zip release \
	lint test test-coverage test-integration-env test-unit \
	test-matrix deprecation-report check-php-versions print-supported-php-versions php-cli-image \
	clean clean-dist clean-test clean-vendor

.PHONY: $(TARGETS)
.default: all

docker-build: install-vendor
	$(DOCKER_COMPOSE) build php nginx

.PHONY: docker-build

# Local development targets without Docker
DIST_PREFIX = learnosity_sdk-
SRC_VERSION := $(shell git describe | sed s/^v//)
DIST = $(DIST_PREFIX)$(SRC_VERSION)

COMPOSER = $(RUN_PHP) composer
COMPOSER_INSTALL_FLAGS = --no-interaction --optimize-autoloader --classmap-authoritative

PHPCS = $(RUN_PHP) ./vendor/bin/phpcs
PHPUNIT = $(RUN_PHP) ./vendor/bin/phpunit

quickstart: $(if $(DOCKER),docker-build) $(if $(DOCKER),docker,local)-quickstart

docker-quickstart: VENDOR_FLAGS = --no-dev
docker-quickstart: install-vendor
	$(DOCKER_COMPOSE) up -d

local-quickstart: VENDOR_FLAGS = --no-dev
local-quickstart: install-vendor
	php -S localhost:8000 -t docs/quickstart

check-quickstart: vendor/autoload.php
	$(COMPOSER) install $(COMPOSER_INSTALL_FLAGS) --no-dev;

php-cli-image:
	$(DOCKER) build --build-arg PHP_VERSION=$(PHP_VERSION) --build-arg COMPOSER_VERSION=$(COMPOSER_VERSION) -t $(PHP_CLI_IMAGE) -f docker/php-cli/Dockerfile .

print-supported-php-versions:
	@printf '%s\n' $(SUPPORTED_PHP_VERSIONS) | jq -Rnc '[inputs]'

check-php-versions:
	@want='>=$(firstword $(SUPPORTED_PHP_VERSIONS))'; \
	got=$$(jq -r '.require.php' composer.json); \
	if [ "$$got" != "$$want" ]; then \
		echo "composer.json require.php is '$$got' but SUPPORTED_PHP_VERSIONS starts at $(firstword $(SUPPORTED_PHP_VERSIONS)) (expected '$$want')" >&2; \
		exit 1; \
	fi

###
# internal tooling rules
####
build: $(PHP_CLI_IMAGE_DEP) install-vendor

devbuild: build

prodbuild: VENDOR_FLAGS = --no-dev
prodbuild: install-vendor

release:
	@./release.sh

lint: build
	$(PHPCS) src

test: build
	$(PHPUNIT) $(if $(subst 7.1,,$(PHP_TARGET)),--do-not-cache-result) $(ARGS_PHPUNIT)

test-coverage: build
	XDEBUG_MODE=coverage $(PHPUNIT) --do-not-cache-result $(ARGS_PHPUNIT)

test-unit: build
	$(PHPUNIT) --do-not-cache-result --testsuite unit $(ARGS_PHPUNIT)

test-integration-env: build
	$(PHPUNIT) --do-not-cache-result --testsuite integration $(ARGS_PHPUNIT)

# lint and unit tests on every supported PHP version
test-matrix:
	@set -e; for v in $(SUPPORTED_PHP_VERSIONS); do \
		echo "=== PHP $$v"; \
		$(MAKE) --no-print-directory clean-vendor; \
		$(MAKE) --no-print-directory lint test-unit PHP_VERSION=$$v; \
	done

# PHP warnings, notices and deprecations from install, lint and unit tests
deprecation-report: build
	@mkdir -p $(REPORTS_DIR)/deprecations
	{ $(COMPOSER) install $(COMPOSER_INSTALL_FLAGS) 2>&1; \
	  $(PHPCS) src 2>&1; \
	  $(PHPUNIT) --do-not-cache-result --testsuite unit --display-deprecations --display-notices --display-warnings 2>&1; } \
	| grep -E 'Deprecated|Warning|Notice|deprecat' \
	| sed -E 's#$(CURDIR)/##; s#/app/##; s/ on line [0-9]+//; s/:[0-9]+$$//' | sort -u \
	> $(REPORTS_DIR)/deprecations/php-$(PHP_VERSION).txt || true
	@echo "Wrote $(REPORTS_DIR)/deprecations/php-$(PHP_VERSION).txt ($$(wc -l < $(REPORTS_DIR)/deprecations/php-$(PHP_VERSION).txt | tr -d ' ') lines)"

###
# dist rules
###
dist: dist-test

dist-zip: clean-test clean-dist
	mkdir -p .$(DIST)
	cp -R * .version .$(DIST)
	mv .$(DIST) $(DIST)
	rm -rf $(DIST)/vendor/
	$(COMPOSER) install --working-dir=$(DIST) $(COMPOSER_INSTALL_FLAGS) --no-dev
	rm -rf $(DIST)/release.sh
	zip -qr $(DIST).zip $(DIST)

dist-test: dist-zip install-vendor
	$(RUN_PHP) sh -c "cd $(DIST) && composer install $(COMPOSER_INSTALL_FLAGS) && ./vendor/bin/phpunit --do-not-cache-result --no-logging"

###
# install vendor rules
###
install-vendor: composer.lock
composer.lock: composer.json | $(PHP_CLI_IMAGE_DEP)
	$(COMPOSER) install $(COMPOSER_INSTALL_FLAGS) $(VENDOR_FLAGS)

clean: clean-dist clean-test clean-vendor
	rm -rf $(DIST_PREFIX)*.zip
	$(if $(DOCKER),$(DOCKER_COMPOSE) down -v)
	$(if $(DOCKER),-$(DOCKER) image rm $(PHP_CLI_IMAGE))

clean-dist:
	rm -rf $(DIST_PREFIX)*/

clean-test:
	rm -rf $(REPORTS_DIR)

clean-vendor:
	rm -rf vendor
	rm -f composer.lock

# Package contents
PKG_CONTENTS = .version \
	CONTRIBUTING.md LICENSE.md README.md REFERENCE.md ChangeLog.md \
	composer.json bootstrap.php phpunit.xml \
	docs src

$(DIST):
	mkdir -p $(DIST)
	cp -R $(PKG_CONTENTS) $(DIST)

$(DIST)/vendor: $(DIST)
	cd $(DIST) && $(COMPOSER) install $(COMPOSER_INSTALL_FLAGS) --no-dev

$(DIST).zip: $(DIST)/vendor
	zip -qr $(DIST).zip $(DIST)
