# DS get (iOS)

Client Download Station natif pour iPhone (SwiftUI). Se connecte directement à DSM (HTTPS), sans proxy.

## Obtenir l'IPA

1. Crée un dépôt GitHub (privé conseillé) et pousse tout ce dossier sur la branche `main`.
2. Onglet **Actions** : le workflow « Build IPA » se lance tout seul (≈ 3 min).
3. À la fin, l'IPA est dans **Releases → Dernière version → DSGet.ipa** (téléchargeable depuis Safari sur l'iPhone) et aussi dans les artefacts du run.
4. Ouvre l'IPA avec SideStore (ou LiveContainer) pour l'installer.

Un nouveau `git push` sur `main` recompile et remplace l'IPA.

## Fonctions

- Connexion DSM (2FA géré), session conservée
- Liste temps réel (3 s) : progression, vitesse, temps restant, filtres
- Glisser une ligne : pause / reprise / suppression ; toucher une ligne : menu
- Bouton + : liens HTTP/FTP, magnets, fichiers .torrent
- Les liens `magnet:` touchés dans Safari s'ouvrent dans l'app
