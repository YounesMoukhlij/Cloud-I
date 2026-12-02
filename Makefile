INVENTORY       ?= inventory/hosts.ini
VAULT_PASS_FILE ?= .vault_pass
LIMIT           ?=
ARGS            ?=

PLAYBOOK  = ansible-playbook -i $(INVENTORY)
VAULT_OPT = $(if $(wildcard $(VAULT_PASS_FILE)),--vault-password-file $(VAULT_PASS_FILE),--ask-vault-pass)
LIMIT_OPT = $(if $(LIMIT),--limit $(LIMIT),)
RUN       = $(PLAYBOOK) $(VAULT_OPT) $(LIMIT_OPT) $(ARGS)

.DEFAULT_GOAL := help
.PHONY: help deps secrets vault-view vault-edit ping deploy status reboot down purge syntax lint

help: ## Show this help
	@grep -E '^[a-zA-Z_-]+:.*?## ' $(MAKEFILE_LIST) | awk 'BEGIN {FS = ":.*?## "}; {printf "  \033[36m%-12s\033[0m %s\n", $$1, $$2}'
	@echo ""
	@echo "  Options: LIMIT=<host>  ARGS='<extra ansible-playbook args>'  INVENTORY=<file>"

deps: ## Install the required Ansible collections
	ansible-galaxy collection install -r requirements.yml

secrets: ## Generate random secrets in an encrypted vault.yml
	./scripts/gen-secrets.sh

vault-view: ## Show the decrypted secrets
	ansible-vault view $(VAULT_OPT) inventory/group_vars/all/vault.yml

vault-edit: ## Edit the encrypted secrets
	ansible-vault edit $(VAULT_OPT) inventory/group_vars/all/vault.yml

$(INVENTORY):
	@echo "Missing $(INVENTORY). Run: cp inventory/hosts.ini.example $(INVENTORY) and edit it." && exit 1

ping: $(INVENTORY) ## Check that every server is reachable
	ansible -i $(INVENTORY) $(VAULT_OPT) $(LIMIT_OPT) cloud1 -m ansible.builtin.ping

deploy: $(INVENTORY) ## Deploy (or update) the site on every server in parallel
	$(RUN) site.yml

status: $(INVENTORY) ## Show the containers running on every server
	ansible -i $(INVENTORY) $(VAULT_OPT) $(LIMIT_OPT) cloud1 -b -m ansible.builtin.command \
		-a "docker compose --project-directory /opt/cloud1 ps"

reboot: $(INVENTORY) ## Reboot the servers and check that the site and its data come back
	$(RUN) reboot.yml

down: $(INVENTORY) ## Stop the stack (data is kept)
	$(RUN) destroy.yml

purge: $(INVENTORY) ## Stop the stack and DELETE all its data
	@read -p "This deletes the database and uploads on the servers. Type 'yes': " ans && [ "$$ans" = yes ]
	$(RUN) destroy.yml -e purge=true

syntax: ## Check the playbook syntax
	ANSIBLE_INVENTORY=inventory/hosts.ini.example ansible-playbook --syntax-check site.yml reboot.yml destroy.yml

lint: ## Run ansible-lint and yamllint
	yamllint .
	ansible-lint
