ifneq (,$(wildcard .env))
include .env
export
endif

COMPOSE ?= docker-compose
.DEFAULT_GOAL := help

.PHONY: help build up down run run-extract run-pdi status logs logs-all \
        inspect-denodo inspect-s3 verify-mysql shell-denodo shell-s3 shell-mysql \
        test-unit test-e2e test clean

help: ## Show available Make targets
	@echo "Denodo -> Python TSV -> S3 Mount -> Pentaho PDI -> MySQL"
	@echo ""
	@awk 'BEGIN {FS = ":.*## "} /^[a-zA-Z0-9_-]+:.*## / {printf "  \033[36m%-16s\033[0m %s\n", $$1, $$2}' $(MAKEFILE_LIST)

build: ## Build all custom Docker images (s3-mount, python-extractor, pentaho-pdi)
	$(COMPOSE) build

up: ## Start core infra services (denodo-vdp, minio, s3-mount, mysql-db) in background
	$(COMPOSE) up -d --build denodo-vdp minio minio-init s3-mount mysql-db

run: ## Build and run the full end-to-end ETL pipeline
	$(COMPOSE) up --build --abort-on-container-exit pentaho-pdi

run-extract: ## Re-run only the Python Denodo-to-S3 TSV extraction step
	$(COMPOSE) up --build --no-deps python-extractor

run-pdi: ## Re-run only the Pentaho PDI S3-to-MySQL job
	$(COMPOSE) up --build --no-deps pentaho-pdi

status: ## Show status of all containers
	$(COMPOSE) ps -a

logs: ## Follow logs for python-extractor and pentaho-pdi
	$(COMPOSE) logs -f python-extractor pentaho-pdi

logs-all: ## Follow logs for all services
	$(COMPOSE) logs -f

inspect-denodo: ## Query row counts and sample rows from the 3 Denodo views
	docker exec denodo-vdp psql -U $(DENODO_USER) -d $(DENODO_DB) -c "\
		SELECT 'v_customers' AS view_name, COUNT(*) AS rows FROM $(DENODO_SCHEMA).v_customers \
		UNION ALL \
		SELECT 'v_products', COUNT(*) FROM $(DENODO_SCHEMA).v_products \
		UNION ALL \
		SELECT 'v_orders', COUNT(*) FROM $(DENODO_SCHEMA).v_orders;"

inspect-s3: ## List and preview TSV files inside the Docker S3 mount (/mnt/s3/tsv)
	docker exec s3-mount ls -lh $(S3_MOUNT_PATH)/$(S3_SUBDIR)
	@echo "--- v_customers.tsv (head) ---"
	docker exec s3-mount head -n 5 $(S3_MOUNT_PATH)/$(S3_SUBDIR)/v_customers.tsv
	@echo "--- v_products.tsv (head) ---"
	docker exec s3-mount head -n 5 $(S3_MOUNT_PATH)/$(S3_SUBDIR)/v_products.tsv
	@echo "--- v_orders.tsv (head) ---"
	docker exec s3-mount head -n 5 $(S3_MOUNT_PATH)/$(S3_SUBDIR)/v_orders.tsv

verify-mysql: ## Verify loaded & processed records in MySQL analytics_dw
	docker exec mysql-db mysql -u$(MYSQL_USER) -p$(MYSQL_PASSWORD) $(MYSQL_DATABASE) -e "\
		SELECT 'dim_customers' AS table_name, COUNT(*) AS row_count FROM dim_customers \
		UNION ALL \
		SELECT 'dim_products', COUNT(*) FROM dim_products \
		UNION ALL \
		SELECT 'fact_orders', COUNT(*) FROM fact_orders; \
		SELECT * FROM dim_customers LIMIT 5; \
		SELECT * FROM dim_products LIMIT 5; \
		SELECT order_id, customer_name, sku, quantity, gross_amount, discount_amount, net_amount, order_status FROM fact_orders ORDER BY order_id; \
		SELECT * FROM etl_batch_log;"

shell-denodo: ## Open a psql shell to denodo-vdp
	docker exec -it denodo-vdp psql -U $(DENODO_USER) -d $(DENODO_DB)

shell-s3: ## Open a bash shell inside the s3-mount container
	docker exec -it s3-mount bash

shell-mysql: ## Open a mysql shell to analytics_dw
	docker exec -it mysql-db mysql -u$(MYSQL_USER) -p$(MYSQL_PASSWORD) $(MYSQL_DATABASE)

test-unit: ## Run fast unit and static SQL/Kettle contract tests (no Docker needed)
	python3 -m unittest tests/test_static_and_unit.py -v

test-e2e: ## Run full Docker end-to-end automated tests (Denodo -> S3 -> PDI -> MySQL)
	E2E_FRESH=$${E2E_FRESH:-1} E2E_CLEANUP=$${E2E_CLEANUP:-0} python3 -m unittest tests/test_e2e_pipeline.py -v

test: test-unit test-e2e ## Run unit/contract tests followed by full Docker E2E tests

down: ## Stop containers while keeping persisted volumes
	$(COMPOSE) down --remove-orphans

clean: ## Stop containers and delete all volumes and persisted data
	$(COMPOSE) down -v --remove-orphans
