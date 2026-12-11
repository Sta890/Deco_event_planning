# Scripts de démonstration

Depuis `Backend/` (PowerShell) :

```powershell
# 1. Remise à zéro de la base + redémarrage de l'API + seed
.\scripts\demo-reset.ps1

# 2. Parcours complet automatisé
.\scripts\demo-smoke.ps1

# 3. Sauvegarde / restauration
.\scripts\demo-backup.ps1
.\scripts\demo-restore.ps1 -File .\backups\decoevent-YYYYMMDD-HHMMSS.sql
```

Si PowerShell bloque l'exécution :

```powershell
powershell -ExecutionPolicy Bypass -File .\scripts\demo-reset.ps1
```

Les scripts lisent `infras/.env` s'il existe (ports, nom de base, mot de passe)
et utilisent sinon les valeurs par défaut du compose (`8070`, `decoevent`, `1234`).

`demo-smoke.ps1` vérifie :

`login -> prestation -> devis -> validation -> facture -> paiement -> portail client -> dashboard`

Il échoue avec un code non nul et le corps de la réponse HTTP en cas de problème.

Les dumps sont ignorés par Git (`backups/`).
