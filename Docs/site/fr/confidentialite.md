---
title: Politique de confidentialité de Buvard
lang: fr
permalink: /fr/confidentialite/
---

En vigueur depuis le 26 novembre 2026.

Cette politique s’applique à Buvard pour Mac et à l’Éditeur Buvard, l’éditeur de texte fourni avec l’app.
João Pedro Costa en est responsable. Vous pouvez lui écrire à [joaopedrocosta1@acm.org](mailto:joaopedrocosta1@acm.org).

## En bref

- **Le développeur ne collecte aucune donnée vous concernant.** Buvard fonctionne sans serveur propre, compte
  Buvard, connexion, publicité, télémétrie ni service d’analyse tiers. Le développeur n’a pas accès à vos tableaux.
- Vos tableaux restent **sur votre Mac** et, si vous utilisez iCloud, **dans votre compte iCloud**.
- Certaines fonctions communiquent avec des **services Apple** (Météo, Plans, Apple Music, recherche de livres,
  iCloud, App Store). Lorsque vous ajoutez un lien à un tableau, Buvard peut aussi contacter **le site du lien
  et les destinations vers lesquelles il renvoie**. Les données transmises dans chaque cas sont décrites ci-dessous.

## Où vos données sont conservées

- **Sur votre Mac**. Les tableaux, les cartes, les copies des fichiers collés ou importés, les aperçus de liens,
  les pochettes d’albums et les réglages se trouvent dans le dossier de l’app, dans l’espace protégé que macOS lui
  réserve (`~/Library/Containers/com.joaocosta.Mural`). L’Éditeur Buvard a son propre dossier
  (`~/Library/Containers/com.joaocosta.Mural.Editor`). Les deux apps partagent un dossier uniquement pour
  transférer un texte de l’éditeur vers un tableau. Au lancement, l’app supprime les éléments restés dans ce
  dossier depuis plus d’un jour.
- **Conservation sur votre Mac**. Les fichiers d’aperçu de liens et les pochettes d’albums sont conservés sur
  disque. Les images de Plans et les prévisions météo restent en mémoire, en dehors du paquet du tableau.
- **Dans votre compte iCloud (CloudKit)**. Quand vous commencez à partager un tableau, il est envoyé à la base
  de données privée de votre compte pour apparaître sur vos autres Mac. Les personnes qui acceptent l’invitation
  y accèdent via la base de données partagée.
- **Dans iCloud Drive**. Lorsque « Conserver des copies dans iCloud Drive » est activé dans Buvard › Réglages… ›
  Général, le dossier Buvard contient une copie `.mural` de chacun de vos tableaux, y compris ceux que vous ne
  partagez pas. Le réglage est activé par défaut et peut être désactivé. Les tableaux reçus d’autres personnes
  sont exclus de ces copies.
- **Références aux fichiers et dossiers du Mac**. Elles s’ouvrent uniquement sur le Mac d’origine. Le partage via
  CloudKit peut inclure la carte. Le chemin et l’autorisation d’accès au fichier d’origine restent sur le Mac.
- **Spotlight**. Buvard rend les noms de vos tableaux accessibles à la recherche Spotlight sur ce Mac. L’index
  exclut le contenu des cartes et les tableaux reçus d’autres personnes.

iCloud et iCloud Drive sont des services Apple associés à votre compte. Le développeur n’y a pas accès.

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
  nécessite un abonnement Apple Music. L’app ne conserve aucun fichier audio. Les pochettes d’albums sont
  téléchargées depuis une adresse fournie par Apple, conservées uniquement sur votre Mac et exclues du partage
  de tableaux. L’Éditeur Buvard utilise le réseau uniquement pour les recherches dans le catalogue Apple Music.
- **Recherche de livres**. Le terme que vous saisissez (jusqu’à 120 caractères) et le pays de la région définie
  sur votre Mac sont envoyés au service de recherche d’Apple (`itunes.apple.com`), sans cookies ni données de compte.
- **iCloud et partage (CloudKit)**. Les personnes invitées et, si l’accès par lien est activé, les personnes qui
  disposent du lien peuvent consulter le tableau et suivre les modifications. Cela inclut les notes, les
  informations de contacts et de rappels ajoutées au tableau, ainsi que les adresses d’images distantes. Les
  fichiers d’aperçu des liens et les pochettes restent sur le Mac. Les nouvelles invitations donnent un accès
  en lecture seule. Des invitations anciennes peuvent encore afficher une autorisation de modification dans
  iCloud, mais cette version de Buvard ouvre tous les tableaux reçus en lecture seule.
- **Localisation des photos et vidéos**. Avant l’envoi par CloudKit, Buvard retire les données de localisation
  qu’il détecte dans les métadonnées et conserve l’original sur votre Mac. Si le retrait échoue, l’app affiche
  un avertissement et exclut le fichier de la synchronisation. La copie complète dans iCloud Drive peut
  conserver les données de localisation d’origine.
- **Vérification de l’achat (StoreKit)**. Au lancement, l’app demande à l’App Store si cette copie a été
  achetée. Un bouton dans les réglages relance la vérification en cas de problème. Votre mot de passe peut
  vous être demandé. Le résultat sert uniquement à afficher un avis. Vos tableaux restent accessibles.

Si vous avez activé le partage des données d’analyse avec les développeurs dans Réglages Système, Apple peut
transmettre au développeur des rapports de plantage et des statistiques d’utilisation agrégées qui ne vous
identifient pas. Ce choix vous appartient. Le partage est effectué par Apple.

## Sites tiers et pages ouvertes dans l’app

- **Aperçu d’un lien**. Lorsqu’une carte apparaît, Buvard peut demander la page, les images et les icônes aux
  sites indiqués par le lien ou par la page. Les serveurs reçoivent l’adresse IP de votre connexion, l’adresse
  demandée, jusqu’à cinq langues préférées de votre Mac et l’identification réseau par défaut du système.
  Les requêtes de Buvard n’utilisent ni cookies, ni identifiants enregistrés, ni cache du système. Elles bloquent
  les adresses du réseau local, y compris lors des redirections. Si le titre manque, macOS peut effectuer une
  requête de secours sans charger d’images ni d’icônes. Cette requête peut suivre une redirection vers le réseau
  local avant la vérification. Buvard écarte le résultat si la destination finale n’est pas publique.
  « Actualiser l’aperçu », dans le menu de la carte, récupère de nouveau l’aperçu.
- **Page ouverte dans l’app**. Quand vous ouvrez une carte de lien, la page se charge comme dans un navigateur
  et le site reçoit les mêmes informations. Les cookies et les données du site restent en mémoire tant que la
  page est ouverte. Ils ne sont pas enregistrés sur votre Mac.
- L’utilisation de ces données dépend de la politique de confidentialité du site.

Les **tableaux importés depuis un fichier ou reçus sur invitation** ne récupèrent sur Internet ni aperçu,
ni pochette, ni prévision météo, ni image de Plans tant que vous ne l’autorisez pas pour ce tableau.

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
  placé dans la Corbeille du Mac. Videz-la pour le supprimer définitivement. Le tableau supprimé est aussi
  retiré d’iCloud (CloudKit). Lorsque « Conserver des copies dans iCloud Drive » est activé et qu’iCloud Drive est
  disponible, sa copie dans le dossier Buvard d’iCloud Drive est aussi placée dans la Corbeille ; si ce réglage est
  désactivé (ou qu’iCloud Drive est indisponible), une copie déjà présente reste en place — y compris ses éventuelles
  métadonnées de localisation d’origine — et doit être supprimée dans le Finder.
- **Mettre fin au partage**. Dans le panneau Partager, utilisez « Gérer les personnes… » pour retirer des
  personnes invitées ou désactiver le lien public. « Retirer d’iCloud… » arrête la synchronisation et retire
  l’accès au tableau via CloudKit pour tout le monde. L’original reste sur ce Mac, et les copies déjà présentes
  dans iCloud Drive sont conservées. Si vous avez reçu le tableau, utilisez « Quitter le tableau partagé… ».
- **Les copies dans iCloud Drive**. Désactivez « Conserver des copies dans iCloud Drive » dans Buvard ›
  Réglages… › Général, puis supprimez le dossier Buvard d’iCloud Drive dans le Finder. Désactiver le réglage
  laisse les copies existantes en place.
- **Toutes les données conservées par l’app dans iCloud**. Dans Réglages Système, choisissez votre nom (compte
  Apple) › iCloud › Gérer le stockage, sélectionnez Buvard et supprimez ses données. Les intitulés peuvent
  varier légèrement suivant la version de macOS.
- **Toutes les données sur votre Mac**. Supprimez l’app et les dossiers
  `~/Library/Containers/com.joaocosta.Mural`, `~/Library/Containers/com.joaocosta.Mural.Editor` et
  `~/Library/Group Containers/33FPG9442W.com.joaocosta.Mural`. Ces dossiers restent sur le Mac si vous
  supprimez uniquement l’app.

Le développeur ne conserve aucune donnée vous concernant. Aucune suppression n’est donc à lui demander.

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
