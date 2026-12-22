# Versions are passed in by the Makefile (SUPPORTED_PHP_VERSIONS)
ARG PHP_VERSION
ARG COMPOSER_VERSION

FROM composer:${COMPOSER_VERSION} AS composer

FROM php:${PHP_VERSION}-cli

RUN apt-get update \
    && apt-get install -y --no-install-recommends git unzip \
    && rm -rf /var/lib/apt/lists/*

COPY --from=composer /usr/bin/composer /usr/bin/composer
COPY docker/php-cli/99-errors.ini /usr/local/etc/php/conf.d/99-errors.ini

WORKDIR /app
