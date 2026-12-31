---
title: Politique de confidentialité de Buvard
lang: fr
permalink: /fr/confidentialite/
---

Cette politique s’applique à Buvard pour Mac et à l’Éditeur Buvard, l’éditeur de texte fourni avec l’app.
João Pedro Costa en est responsable. Vous pouvez lui écrire à [joaopedrocosta1@acm.org](mailto:joaopedrocosta1@acm.org).

## En bref

- Buvard ne transmet pas vos tableaux au développeur. L’app fonctionne sans serveur propre, compte Buvard,
  publicité, télémétrie ni analyse par des tiers.
- Vos tableaux restent **sur votre Mac**. Vous choisissez où enregistrer les copies exportées ou comment les envoyer.
- Certaines fonctions communiquent avec des **services Apple** (Météo, Plans, Apple Music, App Store et Apple Books). Lorsque vous ajoutez un lien à un tableau, Buvard peut aussi contacter **le site du lien
  et les destinations vers lesquelles il renvoie**. Les données transmises dans chaque cas sont décrites ci-dessous.

## Où vos données sont conservées

- **Sur votre Mac**. Les tableaux, les cartes, les copies des fichiers collés ou importés, les aperçus de liens
  et les réglages se trouvent dans le dossier de l’app, dans l’espace protégé que macOS lui
  réserve (`~/Library/Containers/com.joaocosta.Mural`). L’Éditeur Buvard a son propre dossier
  (`~/Library/Containers/com.joaocosta.Mural.Editor`). Les apps partagent les préférences d’apparence, un signal temporaire de lancement et les brouillons
  envoyés aux tableaux. Au lancement, elles suppriment les envois en attente depuis plus d’un jour.
  L’éditeur séparé conserve un brouillon local pour la prochaine ouverture.
- L’exportation en Markdown enregistre le texte à l’emplacement choisi et les copies des images dans un
  sous-dossier. Les images peuvent contenir la position et d’autres métadonnées. Vérifiez-les avant de les
  partager.
- **Conservation sur votre Mac**. Les fichiers d’aperçu de liens sont conservés sur disque. Les images de Plans, les
  prévisions météo et les pochettes de musique restent uniquement en mémoire, en dehors du paquet du tableau. Les
  pochettes enregistrées par d’anciennes versions de test peuvent rester sur le Mac jusqu’à la suppression du tableau.
- **Copies exportées**. Vous pouvez enregistrer un fichier `.buvard` à l’emplacement de votre choix ou l’envoyer
  grâce au menu de partage de macOS. Si vous conservez la copie dans iCloud Drive, Apple stocke ce fichier dans
  votre compte. Buvard n’envoie pas de tableaux dans CloudKit, ne synchronise pas les modifications entre Mac
  et n’enregistre aucune copie automatiquement dans iCloud Drive.
- **Références aux fichiers et dossiers du Mac**. Elles s’ouvrent uniquement sur le Mac d’origine. La copie
  exportée ne contient ni le chemin ni l’autorisation d’accès au fichier d’origine.
- **Spotlight**. Buvard rend les noms de vos tableaux accessibles à la recherche Spotlight sur ce Mac. L’index
  exclut le contenu des cartes et les tableaux reçus d’autres personnes.

## Services Apple utilisés par l’app

Ces requêtes vont directement de votre Mac à Apple. Le développeur ne les reçoit pas. Leur traitement est régi
par la [politique de confidentialité d’Apple](https://www.apple.com/fr/legal/privacy/).

- **Météo (WeatherKit)**. Pour afficher la prévision sur une carte Météo, Buvard envoie les coordonnées (latitude
  et longitude) du lieu que vous avez choisi sur cette carte. Buvard ne demande pas l’accès à la position de votre
  Mac et ne l’utilise pas. Le logo du service est téléchargé depuis une adresse fournie par Apple.
- **Plans (MapKit)**. Le texte que vous saisissez pour rechercher un lieu, la demande d’image pour une carte
  Plans et, lorsque vous collez un lien court de Plans, la consultation de ce lien sur `maps.apple.com`.
- **Apple Music (MusicKit)**. Buvard interroge le catalogue pour afficher des albums, des morceaux et des
  playlists, consulte les playlists de votre bibliothèque pour retrouver celles que vous avez placées sur un
  tableau et permet de les écouter. La fonction utilise votre compte Apple Music, géré par macOS. La lecture
  nécessite un abonnement Apple Music. L’app ne conserve aucun fichier audio. Les pochettes et les noms
  d’artistes restent uniquement en mémoire tant que l’app est ouverte : ils ne sont ni enregistrés sur votre Mac ni
  inclus lorsque vous partagez un tableau. L’Éditeur Buvard n’utilise pas Apple Music.
- **Vérification de l’achat et soutien facultatif (StoreKit)**. Au lancement, l’app demande à l’App Store si cette
  copie a été achetée. Un bouton dans les réglages relance la vérification en cas de problème. Votre mot de passe peut
  vous être demandé. Le résultat sert uniquement à afficher un avis. Vos tableaux restent accessibles. Si vous choisissez
  la contribution facultative pour le développeur (dans Réglages › Général), l’App Store traite entièrement la transaction via StoreKit, sans envoyer de données personnelles ni
  d’historique d’achat au développeur.

Si vous avez activé le partage des données d’analyse avec les développeurs dans Réglages Système, Apple peut
transmettre au développeur des rapports de plantage et des statistiques d’utilisation agrégées qui ne vous
identifient pas. Ce choix vous appartient. Le partage est effectué par Apple.

## Recherche de livres (Apple Books)

Lorsque vous recherchez un livre, le terme saisi (jusqu’à 120 caractères) et le code de région de la boutique sont
envoyés directement de votre Mac à l’API iTunes Search d’Apple (`itunes.apple.com`). La recherche utilise une
connexion sans cookies, identifiants ni cache sur disque. Apple reçoit la requête ; le développeur ne la reçoit pas.
Pour afficher une couverture, l’app demande l’image à Apple (`mzstatic.com`). La fiche peut conserver l’adresse de la couverture.
Buvard dessine les couvertures des résultats et des cartes sans télécharger les images des éditeurs.

## Exportation et envoi de copies

Un fichier `.buvard` peut contenir le texte des cartes, des notes, des informations sur les contacts et les
rappels, des pièces jointes et, pour les cartes de lien, l’adresse, le titre de la page et le nom du site. Les images
et les résumés des aperçus ne figurent pas dans la copie. Lorsque vous enregistrez une copie, vous pouvez
choisir d’inclure ou non la localisation des photos et des vidéos. Buvard prépare les copies envoyées via le menu
de partage de macOS sans ces métadonnées de localisation et conserve l’original sur votre Mac.

## Sites tiers et pages ouvertes dans l’app

- **Aperçu d’un lien**. Lorsqu’une carte apparaît, Buvard peut demander la page, les images et les icônes aux
  sites indiqués par le lien ou par la page. Les serveurs reçoivent l’adresse IP de votre connexion, l’adresse
  demandée, jusqu’à cinq langues préférées de votre Mac et l’identification réseau par défaut du système.
  Les requêtes de Buvard n’utilisent ni cookies, ni identifiants enregistrés, ni cache du système. Elles bloquent
  les adresses du réseau local, y compris lors des redirections.
  « Actualiser l’aperçu », dans le menu de la carte, récupère de nouveau l’aperçu.
- **Page ouverte dans l’app**. Quand vous ouvrez une carte de lien, la page se charge comme dans un navigateur
  et le site reçoit les mêmes informations. Les cookies et les données du site restent en mémoire tant que la
  page est ouverte. Ils ne sont pas enregistrés sur votre Mac.
- L’utilisation de ces données dépend de la politique de confidentialité du site.

Les **tableaux importés depuis un fichier** ne récupèrent sur Internet ni aperçu,
ni pochette, ni prévision météo, ni image de Plans tant que vous ne l’autorisez pas pour ce tableau. Pour
retirer cette autorisation, ouvrez le tableau et choisissez Fichier › Informations sur le tableau… › Bloquer le contenu
web. Si l’app indique que le blocage ne dure que jusqu’à sa fermeture, recommencez pour l’enregistrer.

## Autorisations demandées par l’app

macOS demande une autorisation quand vous utilisez la fonction concernée. Vous pouvez ensuite la modifier
dans Réglages Système › Confidentialité et sécurité.

- **Calendriers (accès complet)**. Pour afficher sur un tableau les événements que vous choisissez et les
  retrouver lorsqu’ils changent. Buvard lit les événements sans les modifier.
- **Rappels (accès complet)**. Pour afficher sur un tableau les rappels que vous choisissez et cocher ou
  décocher leur état d’achèvement depuis la carte. Supprimer la carte ne supprime pas le rappel.
- **Apple Music**. Pour écouter et afficher les morceaux des albums et playlists que vous placez sur un tableau,
  et retrouver les playlists issues de votre bibliothèque.
- **Automatisation de l’app Raccourcis**. Pour répertorier vos raccourcis (nom, sous-titre, couleur et dossier)
  afin que vous puissiez en choisir un pour un tableau. Cette autorisation ne sert ni à exécuter, ni à créer,
  ni à modifier des raccourcis. Le bouton « Exécuter » d’une carte demande à Raccourcis d’exécuter le raccourci,
  uniquement sur vos propres tableaux qui n’ont pas été importés.
- **Fichiers et dossiers que vous choisissez**. Buvard ouvre ou enregistre uniquement les éléments sélectionnés
  dans la fenêtre du système ou glissés sur l’app.
- **Photos**. Le sélecteur de photos du système fournit uniquement les photos et vidéos que vous choisissez.
  Buvard ne demande pas l’accès à votre photothèque.
- Buvard **ne demande pas** l’accès à la localisation, aux contacts, à la caméra ni au microphone. Pour créer
  une carte de contact, collez un contact ou choisissez un fichier vCard.

## Comment supprimer vos données

- **Un tableau**. Choisissez Fichier › Supprimer le tableau… ou faites un clic droit sur le tableau. Il est
  placé dans la Corbeille du Mac. Videz-la pour le supprimer définitivement.
- **Copies exportées**. Supprimez dans le Finder les copies enregistrées sur votre Mac ou dans iCloud Drive. La
  suppression d’un tableau dans Buvard ne supprime ni les fichiers exportés, ni les copies envoyées, ni les
  copies dans iCloud Drive ou les données dans CloudKit des anciennes versions de test. Les anciennes copies
  peuvent contenir les métadonnées de localisation des fichiers d’origine.
- **Toutes les données sur votre Mac**. Supprimez l’app et les dossiers
  `~/Library/Containers/com.joaocosta.Mural`, `~/Library/Containers/com.joaocosta.Mural.Editor` et
  `~/Library/Group Containers/33FPG9442W.com.joaocosta.Mural`. Ces dossiers restent sur le Mac si vous
  supprimez uniquement l’app.

Si vous écrivez à l’assistance, le développeur reçoit votre adresse e-mail et le contenu que vous choisissez
de partager pour traiter votre demande. Évitez les données personnelles superflues. Pour demander l’accès à
ces messages, leur rectification ou leur suppression, utilisez les coordonnées ci-dessous. Supprimez
séparément les copies exportées et vérifiez vos sauvegardes.

## Enfants

La classification d’âge proposée pour Buvard est de 16+, car l’app peut ouvrir des pages du Web ouvert.
Buvard n’est pas destiné aux enfants. Le développeur ne collecte aucune donnée personnelle par l’app,
y compris celles des enfants.

## Modifications de cette politique

Si l’app commence à traiter les données différemment, cette page sera mise à jour au préalable et la date
en haut de la page sera modifiée.

## Contact

Pour toute question sur la confidentialité, écrivez à [joaopedrocosta1@acm.org](mailto:joaopedrocosta1@acm.org).

[Accueil](../) · [Assistance](../assistance/) · [Português (Brasil)](../../privacidade/) · [English](../../en/privacy/) · [Español](../../es/privacidad/) · [Deutsch](../../de/datenschutz/)
