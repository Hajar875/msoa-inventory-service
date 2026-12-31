# Lab 9 — Résilience et sécurité du service Inventory

[Guide de lancement](README.md) · [Image Docker Hub](https://hub.docker.com/r/hajar21/inventory-service)

## Q1–3 · Adaptation à la charge

Le **Horizontal Pod Autoscaler (HPA)** ajuste le nombre de réplicas selon la charge CPU. Cette approche convient aux ventes flash, car plusieurs pods peuvent traiter les requêtes en parallèle. Un VPA seul modifierait les ressources de chaque pod sans augmenter leur nombre.

Chaque essai démarre avec **3 pods**. Chaque pod demande **200 mCPU**. Le [HPA](k8s/inventory-hpa.yaml) vise **70 %** d’utilisation et maintient entre **1 et 6 réplicas**.

| Scénario | Utilisation théorique | Réplicas attendus | CPU mesuré par le HPA | Pods prêts |
|---|---|---|---|---|
| Charge normale | 40 / 200 = 20 % | ⌈3 × 20 / 70⌉ = 1 | 23 % | 1 sur 1 |
| Vente flash | 180 / 200 = 90 % | ⌈3 × 90 / 70⌉ = 4 | 93 % | 4 sur 4 |

**Les deux décisions correspondent aux prévisions.** Les essais sur Docker Desktop ont simulé la charge CPU avec une boucle active pendant 4 ou 18 ms par tranche de 100 ms. Ils utilisaient PostgreSQL et l’image locale `inventory-lab9:local`, avant l’ajout des certificats.

Les mesures ponctuelles par pod étaient de 35, 40 et 46 mCPU en charge normale, puis de 186, 118 et 184 mCPU en vente flash. Ces relevés précèdent les décisions du HPA. Les fenêtres de mesure diffèrent. Pour accélérer le test de baisse, la fenêtre de stabilisation a été temporairement réduite à zéro.

```sh
kubectl -n lab9-scale top pods
kubectl -n lab9-scale get hpa
kubectl -n lab9-scale get deploy
```

### Rétablissement des métriques

Metrics Server ne pouvait pas vérifier le certificat du kubelet. Sur ce nœud local, la priorité donnée à `Hostname` et le montage en lecture seule de `/var/lib/kubelet/pki/kubelet.crt` ont rétabli la collecte. L’option `--kubelet-certificate-authority=/etc/kubelet.crt` a permis de conserver la vérification TLS. L’API des métriques est passée de `MissingEndpoints` à `Available=True`.

## Q4–7 · Authentification et autorisation

La page d’accueil d’Inventory est publique. Auth expose l’inscription et la connexion, puis signe un JWT en HS256 valable une heure par défaut. La passerelle transmet l’en-tête `Authorization`.

Inventory vérifie la signature, le sujet (`sub`), les dates (`iat`, `exp`), l’émetteur (`iss`), l’audience (`aud`) et la permission requise (`scope`). Ces contrôles s’appliquent aussi aux appels directs. Seul Auth consulte la liste de révocation fondée sur `jti`. Un jeton révoqué peut donc rester utilisable dans Inventory jusqu’à son expiration.

| Scénario testé | Résultat | Explication |
|---|---|---|
| Lecture sans jeton | 401 | Identité absente |
| Jeton invalide ou expiré | 401 | Échec de la validation |
| Modification par un client en lecture seule | 403 | Permission d’écriture absente |
| Lecture avec `inventory:read` | 200 | Accès autorisé |

Les clients authentifiés peuvent consulter le stock et vérifier un panier. Les administrateurs peuvent aussi modifier le disponible, réserver et libérer du stock. Le [tableau des routes](README.md#api-http) détaille les permissions.

Les essais via la passerelle avec SQLite temporaire ont confirmé l’inscription (201), la connexion (200) et la consultation du profil (200). Les quatre tests automatisés ont également réussi, y compris le contrôle des cinq routes HTTP.

## Q8–10 · Authentification mutuelle entre Orders et Inventory

Orders appelle Inventory par gRPC pour vérifier, réserver et libérer du stock. Une autorité de certification dédiée signe le certificat serveur d’Inventory et le certificat client d’Orders. Chaque service conserve sa propre clé privée et le certificat public de l’autorité.

| Certificat client | Résultat de l’appel `Check` |
|---|---|
| Certificat Orders valide | La vérification du stock réussit. |
| Aucun certificat | Le serveur refuse la connexion avant le traitement de la requête. |
| Certificat signé par une autre autorité | Le serveur rejette la signature. |

Dans les deux cas de refus, gRPC renvoie `UNAVAILABLE`. Les journaux TLS permettent de distinguer les causes. Les connexions à PostgreSQL et à Kafka nécessitent leur propre configuration TLS.

## Q11–12 · Accès des partenaires avec OAuth 2.0

| Client | Propriétaire des ressources | Permissions proposées | Restriction |
|---|---|---|---|
| Cabinet comptable | Direction financière | `payments:read` | Consulter les transactions sans effectuer de remboursement |
| Système de gestion des stocks | Exploitant | `inventory:read`, `inventory:write` | Modifier uniquement le disponible |
| Application fournisseur | Fournisseur authentifié | `catalog:create`, `catalog:update` | Créer ou modifier uniquement ses propres produits |

Le flux **Client Credentials** permet au système de gestion des stocks de fonctionner sans intervention humaine. Le partenaire s’authentifie auprès de `POST /auth/oauth/token` avec HTTP Basic. Le formulaire contient `grant_type=client_credentials` et les permissions demandées, séparées par des espaces. Le jeton expire après **15 minutes**. HTTPS est requis hors test local.

| Test via la passerelle | Résultat |
|---|---|
| Demande de `inventory:reserve` | 400 · `invalid_scope` |
| Lecture avec un jeton de lecture seule | 200 |
| Écriture avec le même jeton | 403 |
| Modification avec `inventory:write`, puis lecture avec `inventory:read` | 200 pour les deux appels, stock confirmé à 12 |

## Vérification de l’image publiée

- **PostgreSQL 16** — Le stock disponible est passé de 12 à 10 après réservation, puis à 12 après libération. Une quantité négative a renvoyé 422. La tentative de réservation du partenaire a renvoyé 403.
- **Kubernetes** — Les trois pods Inventory sont devenus prêts. Chacun a redémarré une fois lors du démarrage simultané avec PostgreSQL. Le guide prévoit désormais un démarrage en deux étapes.
- **Docker Hub** — Les tags `lab9` et `latest` partageaient la même empreinte au moment des tests.

```text
sha256:0a91e56727acab09ab80c3620c9a86e4868ca251dad725275317513ea32f79d0
```
