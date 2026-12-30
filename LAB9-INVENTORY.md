# Lab 9 — Inventory | Résultats finaux

## Q1–3. HPA sur Docker Desktop

HPA répartit les requêtes entre pods sans modifier les ressources individuelles. VPA seul ne crée pas de capacité horizontale. CPU demandé 200m, cible 70 %, bornes 1–6, départ 3 pods par essai.

| Charge | CPU théorique | Calcul | CPU HPA mesuré | Deployment prêt |
|---|---|---|---|---|
| Normale | 40/200 = 20 % | ceil(3 × 20/70) = 1 | 23 % | 1/1 |
| Vente flash | 180/200 = 90 % | ceil(3 × 90/70) = 4 | 93 % | 4/4 |

Simulation CPU dans les pods inventory-lab9:local avec PostgreSQL, sans trafic commercial. Boucle active 4 ou 18 ms par tranche de 100 ms. Mesures ponctuelles kubectl top pods (35/40/46m et 186/118/184m) antérieures aux décisions HPA. Les fenêtres de mesure et le coût du processus expliquent les écarts. Les deux décisions correspondent au calcul. Stabilisation de baisse réduite à zéro uniquement dans le test. Commandes dans le namespace lab9-scale avec kubectl top pods, kubectl get hpa et kubectl get deploy.
MissingEndpoints résolu sur ce noeud local par priorité Hostname et montage en lecture seule de /var/lib/kubelet/pki/kubelet.crt dans Metrics Server avec --kubelet-certificate-authority=/etc/kubelet.crt. APIService True. Renouveler la confiance lors de la rotation du certificat.

## Q4–7. Contrôle HTTP

Accueil public, inscription et connexion publiques. Auth signe en HS256 pour une heure par défaut. Inventory vérifie signature, expiration, émission, sujet, émetteur et audience puis scope, même en accès direct. jti sert à la révocation côté Auth uniquement. Les JWT déjà émis restent utilisables dans Inventory jusqu’à expiration. GET et check pour clients authentifiés, reserve/release pour ADMIN, PUT du disponible pour ADMIN ou partenaire autorisé. Le gateway transmet Authorization.

Docker local via gateway, base SQLite temporaire : inscription 201, login et me 200, GET sans JWT ou JWT invalide 401, GET client 200, PUT client 403. Quatre tests unitaires/ASGI réussis, expiration comprise. Portée Inventory, sans validation des autres domaines de l’équipe ni Kafka.

## Q8–10. Orders vers Inventory

gRPC Check, Reserve et Release transportent les données de stock. Une AC dédiée signe exclusivement le serveur inventory-service et le client Orders avec usages distincts. Chaque service possède sa seule clé et le certificat public de confiance. Check réel réussi avec certificat valide. Sans certificat et avec une autre AC, UNAVAILABLE avant traitement, journaux serveur confirmant respectivement certificat absent et signature invalide. Les flux Kafka et base nécessitent leur propre TLS.

## Q11–12. Partenaires

| Client | Propriétaire | Ressources et limites |
|---|---|---|
| Cabinet comptable | Direction financière | payments:read transactions, aucun remboursement |
| Système de stock | Exploitant | inventory:read et inventory:write sur disponible, aucune réservation |
| Application fournisseur | Fournisseur authentifié | catalog:create et catalog:update avec contrôle du propriétaire côté serveur |

Client Credentials convient au système automatisé sans utilisateur. POST /auth/oauth/token via gateway, Basic avec INVENTORY_CLIENT_ID et INVENTORY_CLIENT_SECRET, formulaire grant_type=client_credentials et scope séparé par espaces. Jeton 900 s. Test réel : inventory:reserve rejeté 400 invalid_scope, read + write 200, PUT /inventory/api/inventory/1 avec {"stock":12} puis GET 200 et valeur 12 confirmée. HTTPS requis hors test local.

## Exécution

Depuis la racine, exécuter python lab9/certs.py avec OpenSSL puis définir AUTH_JWT_SECRET et INVENTORY_CLIENT_SECRET distincts, aléatoires, au moins 32 caractères, hors dépôt. docker compose up --build. Les certificats locaux expirent après 14 jours. Tests effectués avec sources montées dans les images locales, pas de reconstruction complète. Le déploiement Kubernetes nécessite une image actualisée et le montage des certificats avec INVENTORY_TLS_DIR pour activer gRPC. Les essais HPA utilisent l’image antérieure.

---

## Historique des essais précédents (remplacé par les résultats ci-dessus)

# Lab 9 - Inventory : adaptation à la charge

Le HPA ajuste le nombre de pods selon leur utilisation CPU, sans modifier leurs ressources individuelles. Il convient aux pics de trafic répartissables entre replicas ; le VPA ajuste plutôt les ressources par pod et ne répond pas directement à ce besoin de capacité horizontale.

CPU demandé : 200m par pod ; cible : 70 % ; bornes : 1 à 6 replicas.
Normal : 40m / 200m = 20 % ; ceil(3 x 20 / 70) = 1 replica.
Ventes flash : 180m / 200m = 90 % ; ceil(3 x 90 / 70) = 4 replicas.
Résultats théoriques, à mesurer : l'API du contexte docker-desktop refuse actuellement la connexion sur 127.0.0.1:6443.

## JWT et scopes - Inventory
GET /api/inventory/{productId} et POST /api/inventory/check exigent inventory:read. POST /reserve et /release exigent inventory:reserve.
Le controle verifie la signature HS256, sub, iat, exp, iss, aud et le scope. Il renvoie 401 si le token manque ou est invalide, 403 si le scope est insuffisant et 503 si la configuration manque.
Configuration requise : AUTH_JWT_SECRET (au moins 32 caracteres), INVENTORY_JWT_ISSUER et INVENTORY_JWT_AUDIENCE. Ne pas enregistrer le secret dans le depot.
Integration a aligner : auth-service emet actuellement sub, jti, iat et exp, mais pas iss, aud ni scope. Ses tokens actuels seront donc refuses. Les clients doivent aussi envoyer le bearer token.
Verification : py_compile (Python 3.11) a reussi pour security.py, test_security.py et routes/inventory.py. Les 3 tests unitaires JWT (app.test_security) ont reussi avec PyJWT 2.10.1 et FastAPI 0.162.2 dans un venv isole. Le test ASGI de securite sur les 4 routes inventory a reussi (401 sans token ou expire, 403 si scope insuffisant, 418 lorsque la dependance DB simulee est atteinte). Execute sans reseau dans l'image locale avec PyJWT monte en lecture seule. Ce n'est pas un test de base de donnees ni d'integration reelle avec auth-service, qui reste a aligner.

Configuration : compose.yaml transmet les trois variables JWT depuis l'environnement, sans valeur secrete par defaut. K8s lit ces memes cles dans le Secret inventory-jwt-config (optionnel au demarrage). Sans configuration, les requetes avec token retournent 503. Aucun secret n'a ete cree ni manifeste applique.

Validation locale : docker compose config --quiet a reussi ; kubectl set env --local --list lit les trois references. Ce n'est pas un test de deploiement. Le 30/12, l'API Kubernetes reste inaccessible (EOF / deadline exceeded).

Mise a jour : le cluster docker-desktop est accessible et son noeud est Ready. La validation serveur (dry-run) du Deployment et du HPA a reussi, sans creer de ressources. Le cluster ne contient pas encore inventory et `kubectl top nodes` indique que Metrics API est indisponible. Le test HPA reel reste a faire. Aucun Secret n'existe dans le namespace default ; inventory-db-secret est requis par MySQL et le Deployment. L'image inventory a été reconstruite localement avec les changements JWT avant un test de bout en bout.

Metrics Server v0.9.2 officiel est installé, mais il n'est pas prêt : les journaux montrent un échec TLS car le certificat du kubelet ne contient pas de SAN pour l'adresse IP utilisée. Il contient le nom desktop-control-plane. La vérification TLS n'a pas été désactivée ; le changement de préférence vers le nom d'hôte a été appliqué. Les métriques et le test HPA restent à vérifier.

Image locale `inventory-lab9:local` construite sans publication : 4 tests ont réussi hors réseau dans l'image (JWT et routes ASGI avec base simulée). L'intégration avec la vraie base et auth-service reste à vérifier.

Mise à jour : un smoke test local avec PostgreSQL 16 temporaire a renvoyé 200 et le stock 10 pour GET /api/inventory/1 avec un JWT de test ayant inventory:read, et 401 sans jeton. Les conteneurs et le réseau de test ont été supprimés. Ce test ne valide ni auth-service ni les autres opérations avec une base réelle.

Après la préférence Hostname, Metrics Server atteint desktop-control-plane mais échoue encore avec "certificate signed by unknown authority". La vérification TLS reste active ; le HPA n'a pas été mesuré.

Kubernetes inventory : le manifeste utilise maintenant le port PostgreSQL 5432 et la cle POSTGRES_PASSWORD. postgres-deployment.json ajoute un Deployment PostgreSQL 16 et un PVC ; postgres-service.yaml cible ce Deployment. Dans le namespace temporaire lab9-inventory-test, PostgreSQL et les 3 replicas inventory ont demarre. Avec un JWT de test signe localement, GET /api/inventory/1 a repondu 200 avec stock 10 ; sans jeton, 401. Ce test ne valide ni auth-service ni le HPA. Le namespace temporaire et son PV ont été supprimés. L'APIService métriques a été recréé ; il reste indisponible (MissingEndpoints).