.DEFAULT_GOAL := help
COMPOSE := docker compose

.PHONY: help build up down logs ps deploy

help: ## List the available targets
	@grep -E '^[a-zA-Z_-]+:.*?## .*$$' $(MAKEFILE_LIST) | awk 'BEGIN {FS = ":.*?## "}; {printf "  \033[36m%-8s\033[0m %s\n", $$1, $$2}'

build: ## Build the api image from the Dockerfile
	./scripts/build.sh

up: ## Start the full stack in the background
	./scripts/up.sh

down: ## Stop the stack and remove its containers
	$(COMPOSE) down

logs: ## Follow logs from every service
	$(COMPOSE) logs -f

ps: ## Show the status of every service
	$(COMPOSE) ps

deploy: ## Trigger the gated production deploy workflow
	./scripts/deploy.sh
