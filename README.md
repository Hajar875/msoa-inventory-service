# Inventory Service

Inventory gère les stocks et les réservations de la plateforme e-commerce. Le service expose une API **FastAPI** sur le port `8083` et une interface **gRPC** sécurisée par mTLS sur le port `50051`. Les données sont stockées dans **PostgreSQL**.

[Rapport du Lab 9](LAB9-INVENTORY.md) · [Image Docker Hub](https://hub.docker.com/r/hajar21/inventory-service) · [Contrat gRPC](inventory-service/app/grpc_server/inventory.proto)

## Démarrage local

Installer Docker Compose, Python 3 et OpenSSL. Depuis la racine du dépôt, générer les certificats si le dossier `.lab9-tls` est absent.

```sh
python lab9/certs.py
```

Créer un fichier `.env` à la racine. Git ignore ce fichier et les certificats.

| Variable | Configuration |
|---|---|
| `DB_PASSWORD` | Mot de passe PostgreSQL aléatoire |
| `AUTH_JWT_SECRET` | Clé aléatoire d’au moins 32 caractères, identique à celle du service Auth et distincte du mot de passe |
| `KAFKA_BOOTSTRAP_SERVERS` | Adresse du broker Kafka si la publication des événements est activée |

```sh
docker compose up -d --wait
```

Ouvrir la [documentation interactive](http://127.0.0.1:8083/docs). La base est vide au premier lancement.

Les certificats de test expirent après 14 jours. Pour les renouveler, déplacer l’ancien dossier hors du dépôt, relancer le générateur et redémarrer les deux services avec leurs nouveaux certificats. Orders reçoit uniquement le contenu de `.lab9-tls/orders`.

## API HTTP

Chaque route sous `/api/inventory` exige un jeton transmis dans l’en-tête `Authorization: Bearer <JWT>`.

| Méthode | Route | Permission | Opération |
|---|---|---|---|
| GET | `/{productId}` | `inventory:read` | Consulter le stock disponible |
| POST | `/check` | `inventory:read` | Vérifier la disponibilité d’un panier |
| PUT | `/{productId}` | `inventory:write` | Modifier le disponible en conservant les réservations |
| POST | `/reserve` | `inventory:reserve` | Réserver les quantités demandées |
| POST | `/release` | `inventory:reserve` | Libérer les quantités réservées |

## Tests

### Image publiée et tests locaux

Le dernier test nécessite PowerShell 7.

```sh
docker pull hajar21/inventory-service:lab9
docker run --rm --network none hajar21/inventory-service:lab9 python -m unittest app.test_security app.test_inventory_http
pwsh -NoProfile -File lab9/verify.ps1
```

Pour tester le code local, remplacer la première commande par `docker build -t hajar21/inventory-service:lab9 inventory-service`.

Le [script de vérification](lab9/verify.ps1) crée une base PostgreSQL temporaire, insère un produit et teste les cinq routes HTTP ainsi que trois scénarios mTLS. Il utilise une clé JWT éphémère et supprime son environnement à la fin du test. La livraison des événements Kafka reste hors du périmètre de ce test.

### Intégration avec le projet collectif

Auth, Orders et la passerelle API font partie du projet collectif. Le module [inventory.js](lab9/inventory.js) fournit la fonction `loginInventory` pour une application servie sur la même origine que la passerelle. Le jeton reste en mémoire.

Pour vérifier les droits d’un partenaire, définir `GATEWAY_URL`, `INVENTORY_CLIENT_ID`, `INVENTORY_CLIENT_SECRET` et `PRODUCT_ID` pour un produit existant. Exécuter le test côté serveur afin de garder le secret hors du navigateur.

```sh
python lab9/oauth_check.py
```

## Déploiement Kubernetes

Installer Metrics Server pour le HPA. Dans le namespace cible, préparer les deux premiers Secrets du tableau. La première commande ci-dessous crée le troisième.

| Secret | Clés |
|---|---|
| `inventory-db-secret` | `POSTGRES_PASSWORD` |
| `inventory-jwt-config` | `AUTH_JWT_SECRET`, `INVENTORY_JWT_ISSUER`, `INVENTORY_JWT_AUDIENCE` |
| `inventory-grpc-tls` | `ca.crt`, `tls.crt`, `tls.key` |

```sh
kubectl create secret generic inventory-grpc-tls --from-file=.lab9-tls/inventory
kubectl apply -f k8s/postgres-service.yaml -f k8s/postgres-deployment.json
kubectl rollout status deployment/inventory-postgres
kubectl apply -f k8s/inventory-service.yaml -f k8s/deployment.yaml
kubectl rollout status deployment/inventory-deployment
kubectl apply -f k8s/inventory-hpa.yaml
kubectl top pods
kubectl get hpa,deploy
```

Orders doit utiliser le nom DNS `inventory-service` et son certificat client. Hors environnement local, protéger le point d’entrée HTTP avec HTTPS.
