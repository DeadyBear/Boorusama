<p align="center">
 <img align="center" width=100% alt="Boorusama Logo" src="https://user-images.githubusercontent.com/19619099/177544952-1d963e91-5c6d-40d2-b731-bf84b63aa246.png" />
</p>

[![License](https://img.shields.io/badge/license-GPLv3-blue)](https://www.gnu.org/licenses/gpl-3.0) 
[![Discord](https://img.shields.io/discord/817638254571946006?label=&logo=discord&logoColor=ffffff&color=5865F2)](https://discord.gg/tvyYVxjfBr) 

<p align="center">
  <a href="https://play.google.com/store/apps/details?id=com.degenk.boorusama">
    <img align="center"  width="140" alt="Boorusama Logo" src="http://i.imgur.com/mtGRPuM.png" />
  </a>
</p>

> [!NOTE]
> This is a personal fork of [khoadng/Boorusama](https://github.com/khoadng/Boorusama) with extra features, made by [DeadyBear](https://github.com/DeadyBear). It isn't affiliated with or supported by the original project, and the Google Play badge above leads to the original app. All credit for Boorusama goes to its author and contributors.

## What this fork adds

Mostly made for and used with Danbooru, Gelbooru and Rule34.

### Several sites at once
- **Multi-search:** search all your sites together, with the same image listed once. Likes, bookmarks, downloads and hiding apply to every copy.
- **Tag translation:** searches are rewritten for each site's syntax, and you can match tags that sites name differently.
- **Sync:** copy likes and bookmarks from one site to another. It can be paused and continued later.
- **Save everywhere:** like and bookmark an image on your other sites too, by hand or automatically. Multi-search can add these sites to the ones you searched.
- **Check bookmarks and likes:** see which of your sites an image is already saved on. Thumbnails also mark images bookmarked on another site.
- **Remembered likes:** keeps your likes for Gelbooru-based sites on the device, as those sites don't report them.

### Following
- Follow artists and get one feed of their new posts from several sites.
- Suggestions of artists to follow, based on your bookmarks.
- Search the loaded feed on the device, including `-tag` and parts of a tag.

### My lists
- Make lists of anime you've watched, games you've played or anything else, and show only images from them with a button in every listing.
- See the characters of a title, keep favorite titles and characters (also by long-pressing a tag of a post), and get a feed of their new posts.
- Choose which site pictures of characters and titles come from, and their sorting, rating and number of posts to pick from, or use your own query. Long-press a picture to view, save, lock or replace it, or choose one yourself.
- Find a title or character across all your lists.
- See your favorites as a wall of pictures, and which characters, titles and artists you bookmark most.
- Add a tag to a list by holding it under a post.
- Export the tags of a list to a text file, as a search that leaves them out, and import such a file as a list.
- Merge lists into one, and show titles with the same tag, such as seasons, as one entry.
- Connect a public AniList or MyAnimeList list, choose which anime count, and have it updated once a day.
- Add games from your Backloggd pages, opened inside the app.
- Paste titles or read them from a text or CSV file. Their tags are found by name through Danbooru, and can be changed by hand.

### Search by image
- Find where an image or video was posted, from a file, a post, a pasted link, or a share from another app.
- Uses Danbooru's own search, which needs a login and API key, and optionally SauceNAO with your own key.

### Hiding and blacklists
- Hide single posts or whole artists.
- Hide or show bookmarked posts right from a listing.
- Blacklisted tags you turn off in a listing stay off until you turn them on again.
- Choose which blacklists apply to multi-search.
- Show only the blacklisted posts of a listing.
- Copy one or all blacklisted tags.

### Downloads and bookmarks
- Bookmark and like posts when downloading them. Each can be turned off.
- Like posts when bookmarking them, if you turn that on.
- The downloads list is still there after closing the app.
- Look for a bigger copy of the same picture before downloading from multi-search or Following.
- Exclude tags and find parts of tags in bookmark search.
- An image bookmarked on several sites can be listed once.
- Expired Sankaku bookmark links are renewed.

### Everything else
- See original images instead of small thumbnails in Realbooru's list.
- Edit the tags of posts on Gelbooru and Rule34.
- Load images only when you ask for them.
- Actions for all selected posts from the long-press menu.
- Search in the settings page.
- Backups include hidden posts, followed artists, remembered likes and multi-search choices, with a reminder when there is no recent backup.
- Check whether the original project has changes this build doesn't have.

## Overview

Boorusama is an unofficial, cross-platform client for major booru imageboards. It covers all core functionality and gives you total control over your experience with extra features like bulk downloads, favorite tags, advanced blacklisting, and more.

![Banner_1](./images/banner_2.png)  
![Banner_2](./images/banner_1.png)

## Features

Supported imageboards:
- Danbooru
- Gelbooru 0.2.5, Gelbooru 0.1, Gelbooru 0.2
- e621ng
- e-shushuu
- Zerochan
- Moebooru
- Nozomi.la
- Shimmie2
- Sankaku
- Philomena
- Szurubooru
- Hydrus Network
- Hybooru
- anime-pictures

## Installation

### Prerequisites
- [Flutter SDK](https://docs.flutter.dev/get-started/install)
- [Git](https://git-scm.com/downloads)

### Steps
1. Clone the repository:
```bash
git clone https://github.com/DeadyBear/Boorusama.git
cd Boorusama
```
2. Install dependencies and generate boilerplate code:
```bash
./init.sh
```
3. Connect to an Android device or emulator and run the app:
```bash
flutter run --release
```
Or build an APK and install it manually:
```bash
./build.sh apk --flavor dev
```
The app can check the original project for changes. For that to work, make the original project `origin` before building:
```bash
git remote rename origin fork
git remote add origin https://github.com/khoadng/Boorusama.git
git fetch origin master
```

## Translation

The features this fork adds are only in English. The other translations of the original project are managed via [Weblate](https://weblate.org/en/).

<a href="https://hosted.weblate.org/engage/boorusama/">
<img src="https://hosted.weblate.org/widget/boorusama/multi-auto.svg" alt="Translation status" />
</a>

## Feedback & Issues
For anything about the features listed under [What this fork adds](#what-this-fork-adds), use [this fork](https://github.com/DeadyBear/Boorusama) and please don't report it to the original project.

If something also happens in the original app, report it there: on [Discord](https://discord.gg/tvyYVxjfBr) or by [filing an issue](https://github.com/khoadng/Boorusama/issues/new).

## Contributing
Improvements to Boorusama itself are best sent to the [original project](https://github.com/khoadng/Boorusama), so everyone gets them.

Linux contributors can use the Nix development environment documented in
[docs/nix.md](docs/nix.md).
