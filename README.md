# Inventory Service — Lab 9

[Rapport et résultats des tests](LAB9-INVENTORY.md)

Dépôt individuel du service Inventory. Auth, Orders et Gateway restent dans le projet collectif. Les instructions Compose du rapport concernent ce projet collectif.

## Tests locaux

    docker build -t inventory-lab9:local inventory-service
    docker run --rm --network none inventory-lab9:local python -m unittest app.test_security app.test_inventory_http

PostgreSQL via DATABASE_URL. Définir AUTH_JWT_SECRET, INVENTORY_JWT_ISSUER et INVENTORY_JWT_AUDIENCE comme dans Auth. HTTP sur 8083. Pour gRPC sur 50051, générer les certificats avec python lab9/certs.py et monter uniquement le dossier inventory dans INVENTORY_TLS_DIR.
