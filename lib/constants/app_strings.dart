/// Every word the user sees. Short, friendly, no technical words (CLAUDE.md §5).
abstract final class AppStrings {
  static const String appName = 'MICBOL Player';

  // Tabs (D-08)
  static const String tabHome = 'Home';
  static const String tabMusic = 'Music';
  static const String tabVideos = 'Videos';
  static const String tabCut = 'Cut';

  // Top-bar menu
  static const String moreOptions = 'More options';
  static const String settings = 'Settings';

  // Starter screens (filled in by later stages)
  static const String homeEmptyTitle = 'Nothing played yet';
  static const String homeEmptyBody =
      'Songs, voice notes and videos you play will show here, so you can continue where you stopped.';
  static const String cutEmptyTitle = 'Cut an audio';
  static const String cutEmptyBody =
      'Open any audio (or the sound of a video), keep the part you want and save it as a new file. '
      'Your original file is never changed.';

  // Settings → Look (D-09)
  static const String lookTitle = 'Look';
  static const String lookSystem = 'Like my phone';
  static const String lookLight = 'Light';
  static const String lookDark = 'Dark';
  static const String pureBlack = 'Pure black';
  static const String pureBlackHint = 'Darkest look. Saves battery on many phones.';
  static const String aboutTitle = 'About';
  static const String aboutBody = 'Works without internet. Collects nothing about you.';

  // Library (S2) — access
  static const String musicAccessTitle = 'See the music on your phone';
  static const String musicAccessBody =
      'Allow MICBOL Player to read your music and audio so it can list your songs, recordings and messages. '
      'Nothing leaves your phone, and your files are never changed.';
  static const String videoAccessTitle = 'See the videos on your phone';
  static const String videoAccessBody =
      'Allow MICBOL Player to read your videos so it can list them here. '
      'Nothing leaves your phone, and your files are never changed.';
  static const String allowAccess = 'Allow access';
  static const String openOneFile = 'Open one file instead';
  static const String accessOffTitle = 'Access is turned off';
  static const String musicAccessOffBody =
      'To see your music here, open your phone settings, tap Permissions and allow "Music and audio" '
      '(on older phones: "Storage").';
  static const String videoAccessOffBody =
      'To see your videos here, open your phone settings, tap Permissions and allow "Photos and videos" '
      '(on older phones: "Storage").';
  static const String openPhoneSettings = 'Open phone settings';
  static const String limitedVideos = 'You allowed only some videos.';
  static const String chooseMore = 'Choose more';

  // Library (S2) — lists
  static const String tabFolders = 'Folders';
  static const String tabSongs = 'Songs';
  static const String tabAlbums = 'Albums';
  static const String tabArtists = 'Artists';
  static const String tabPlaylists = 'Playlists';
  static const String search = 'Search';
  static const String searchMusicHint = 'Search songs, artists, folders';
  static const String searchVideosHint = 'Search videos';
  static const String searchNothing = 'Nothing found';
  static const String searchNothingBody = 'Try a shorter word, or check the spelling.';
  static const String refresh = 'Refresh';
  static const String lookingForMusic = 'Looking for music on your phone…';
  static const String lookingForVideos = 'Looking for videos on your phone…';
  static const String noMusicTitle = 'No music found';
  static const String noMusicBody = 'Songs and audio you add to your phone will show here.';
  static const String noVideosTitle = 'No videos found';
  static const String noVideosBody = 'Videos you record or download will show here.';
  static const String someHidden =
      'Some files are hidden (short files, voice notes or hidden folders). You can change this in Settings → Library.';
  static const String readFailedTitle = "Couldn't read your files";
  static const String readFailedBody = 'Something went wrong. Please try again.';
  static const String tryAgain = 'Try again';
  static const String noPlaylistsTitle = 'No playlists yet';
  static const String noPlaylistsBody = 'Soon you can make your own playlists here.';
  static const String unknownArtist = 'Unknown artist';
  static const String unknownAlbum = 'Unknown album';
  static const String phoneStorage = 'Phone storage';
  static const String hideFolder = 'Hide this folder';
  static const String folderHidden = 'Folder hidden. Show it again in Settings → Library.';

  static String songCount(int n) => n == 1 ? '1 song' : '$n songs';
  static String videoCount(int n) => n == 1 ? '1 video' : '$n videos';

  // Sort
  static const String sortBy = 'Sort by';
  static const String whatToSave = 'What to save';
  static const String saveMarkedPart = 'Only the part you marked';
  static String markedPartNote(String from, String to, String length) => '$from to $to · $length';
  static const String saveEverything = 'Everything';
  static String everythingNote(String length) => 'The whole $length';
  static const String folderSortRecent = 'Recently watched';
  static const String folderSortNewest = 'Newest video';
  static const String folderSortMost = 'Most videos';
  static String foldersCount(int n) => n == 1 ? '1 folder' : '$n folders';
  static const String sortName = 'Name';
  static const String sortDateAdded = 'Date added';
  static const String sortLength = 'Length';
  static const String sortSize = 'Size';
  static const String sortReverse = 'Reverse order';

  // Settings → Library
  static const String libraryTitle = 'Library';
  static const String hideShort = 'Hide short files';
  static const String hideShortHint = 'Files under 30 seconds, like ringtones and sound effects.';
  static const String hideVoiceNotes = 'Hide WhatsApp voice notes';
  static const String hideVoiceNotesHint = 'You can still open them with "Open one file".';
  static const String hiddenFolders = 'Hidden folders';
  static const String hiddenFoldersNone = 'None. Long-press a folder in Music or Videos to hide it.';
  static String hiddenFoldersCount(int n) => n == 1 ? '1 folder' : '$n folders';
  static const String showAgain = 'Show again';

  // Player (S3)
  static const String nowPlaying = 'Now playing';
  static const String play = 'Play';
  static const String pause = 'Pause';
  static const String next = 'Next';
  static const String previous = 'Previous';
  static const String back10 = 'Back 10 seconds';
  static const String forward30 = 'Forward 30 seconds';
  static const String closePlayer = 'Close player';
  static const String shuffleOn = 'Shuffle is on';
  static const String shuffleOff = 'Shuffle is off';
  static const String repeatOff = 'Repeat is off';
  static const String repeatAll = 'Repeat all';
  static const String repeatOne = 'Repeat this song';
  static const String speed = 'Speed';
  static const String speedHint = 'Talks are often clear at ×1.25 or ×1.5. The voice keeps its normal pitch.';
  static const String sleepTimer = 'Sleep timer';
  static const String sleepEndOfSong = 'End of this song';
  static const String sleepOff = 'Turn off timer';
  static String sleepMinutesLabel(int m) => m < 60 ? '$m minutes' : (m == 60 ? '1 hour' : '${m ~/ 60} h ${m % 60} min');
  static String sleepLeft(String time) => 'Stops in $time';
  static const String sleepAtEnd = 'Stops at the end of this song';
  static const String boost = 'Volume boost';
  static const String boostHint = 'Makes quiet recordings louder. Very loud songs may crackle.';
  static String boostLabel(int p) => p == 100 ? 'Normal' : '+${p - 100}%';
  static const String abRepeat = 'A-B repeat';
  static const String abSetA = 'Tap again at the end of the part';
  static String abLooping(String a, String b) => 'Repeating $a – $b';
  static const String abHint = 'A-B: tap once at the start of a part, once at its end. It then repeats.';
  static const String bookmarks = 'Bookmarks';
  static const String addBookmark = 'Add bookmark';
  static const String bookmarkAdded = 'Bookmark added';
  static const String addNote = 'Add a note';
  static const String noteHint = 'What is at this moment?';
  static const String noBookmarks = 'No bookmarks yet. Tap the bookmark button to mark a moment.';
  static const String delete = 'Delete';
  static const String save = 'Save';
  static const String cancel = 'Cancel';
  static const String queue = 'Up next';
  static const String removeFromQueue = 'Remove from queue';
  static const String playNext = 'Play next';
  static const String addToQueue = 'Add to queue';
  static const String addedToQueue = 'Added to the queue';
  static const String willPlayNext = 'Will play next';
  static const String playFailed = "Couldn't play this file. It may be damaged or in a format the phone can't read.";
  static const String moreActions = 'More actions';

  // Playlists (S3)
  static const String newPlaylist = 'New playlist';
  static const String playlistName = 'Playlist name';
  static const String create = 'Create';
  static const String rename = 'Rename';
  static const String deletePlaylist = 'Delete playlist';
  static String deletePlaylistAsk(String name) => 'Delete "$name"? The songs stay on your phone.';
  static const String addToPlaylist = 'Add to playlist';
  static String addedToPlaylist(String name) => 'Added to "$name"';
  static const String playAll = 'Play all';
  static const String shuffleAll = 'Shuffle';
  static const String emptyPlaylistTitle = 'This playlist is empty';
  static const String emptyPlaylistBody = 'Long-press a song in Songs, Albums or Folders and choose "Add to playlist".';
  static const String removeFromPlaylist = 'Remove from playlist';

  // Home (S3)
  static String continueAt(String time) => 'Continue where you stopped · $time';
  static const String continuePlaying = 'Continue playing';
  static String heldSpeed(int times) => '$times× speed';
  static const String notNow = 'Not now';
  static const String continueListening = 'Continue where you stopped';
  static String timeLeft(String t) => '$t left';

  // Help: keep playing with the screen off (S3)
  static const String closedTitle = 'When the phone closed the app';
  static const String closedIntro = "From your phone's own record. It stays on this phone.";
  static const String closedNever = 'The phone has not closed the app by itself lately.';
  static const String closedCrash = 'An error in the app';
  static const String closedNotResponding = 'The app stopped answering';
  static const String closedMemory = 'The phone ran out of memory';
  static const String closedBattery = 'The battery saver stopped it';
  static const String closedOther = 'Closed by the phone';
  static String closedDetail(String when, int mb) => '$when · using $mb MB';
  static const String keepPlayingTitle = 'Keep playing when screen is off';
  static const String keepPlayingIntro =
      'Some phones stop apps in the background to save battery. If your music stops when the screen is off, '
      'allow MICBOL Player to run in the background. The names differ a little between phones:';
  static const String keepPlayingSamsung = 'Samsung: Settings → Apps → MICBOL Player → Battery → Unrestricted.';
  static const String keepPlayingTecno =
      'Tecno, Infinix, itel: Settings → Apps → MICBOL Player → Battery (or Power) → allow background activity. '
      'Also lock the app in the recent apps screen (pull it down or tap the lock).';
  static const String keepPlayingXiaomi =
      'Xiaomi, Redmi, Poco: Settings → Apps → MICBOL Player → Battery saver → No restrictions, and turn on Autostart.';
  static const String keepPlayingOther =
      'Other phones: Settings → Apps → MICBOL Player → Battery → Unrestricted or "Don\'t optimise".';
  static const String openAppSettings = 'Open app settings';
  static const String helpTitle = 'Help';

  // Video player (S4)
  static const String back = 'Back';
  static const String subtitles = 'Subtitles';
  static const String soundTrack = 'Sound track';
  static const String smallWindow = 'Small floating window';
  static const String previousVideo = 'Previous video';
  static const String nextVideo = 'Next video';
  static const String forward10 = 'Forward 10 seconds';
  static const String lock = 'Lock';
  static const String unlock = 'Unlock';
  static const String screenLocked = 'Screen locked. Tap the lock to unlock';
  static const String rotate = 'Rotate';
  static const String playAsAudio = 'Play as audio';
  static const String playAsAudioDone =
      'Playing the sound only. To see the video again: "Back to video" in the player.';
  static const String videoFailed = "Couldn't play this video. It may be damaged or in a format the phone can't read.";
  static const String subtitlesOff = 'Off';
  static const String noSubtitlesInVideo = 'This video has no subtitles of its own.';
  static const String chooseSubtitleFile = 'Choose a subtitle file (.srt, .ass, .vtt)';
  static const String subtitleAdded = 'Subtitles added';
  static const String notSubtitleFile = "That file doesn't look like subtitles. Choose a .srt, .ass or .vtt file.";
  static const String subtitleUnreadable = "Couldn't read that file.";
  static const String subtitleTiming = 'Timing';
  static const String subtitleEarlier = 'Earlier';
  static const String subtitleLater = 'Later';
  static const String subtitleSize = 'Size';
  static const List<String> subtitleSizeNames = ['Small', 'Normal', 'Large', 'Extra large'];
  static const String defaultTrack = 'Default';
  static const String oneSoundTrack = 'This video has one sound track.';
  static const String pipNotAvailable = "This phone doesn't offer the small floating window.";
  static const String brightness = 'Brightness';
  static const String volume = 'Volume';
  static String percent(double v) => '${(v * 100).round()}%';

  // Settings → Video (S4)
  static const String videoSettingsTitle = 'Video';
  static const String swipeLevels = 'Swipe for brightness and volume';
  static const String swipeLevelsBody = 'Left side = brightness, right side = volume';
  static const String swipeSeek = 'Swipe sideways to move in the video';
  static const String doubleTapSkip = 'Double-tap to skip 10 seconds';
  static const String doubleTapSkipBody = 'Left side = back, right side = forward';
  static const String pinchZoom = 'Pinch to zoom';
  static const String autoPip = 'Small window when leaving the app';
  static const String autoPipBody = 'A playing video keeps going in a small window when you press Home';

  // Audio editor (S5)
  static const String chooseFileToJoin = 'Choose a file to join';
  static const String otherFiles = 'Other files';
  static const String searchFileHint = 'Search by name';
  static const String allFolders = 'All folders';
  static const String drawingSound = 'Drawing the sound… you can already cut.';
  static const String pictureFailed = "Couldn't draw the sound. You can still cut by time.";
  static const String qualityOriginal = 'Same as the original';
  static const String qualityOriginalNote = 'Fastest: no waiting, no loss of sound';
  static const String chooseFileToCut = 'Choose a file to cut';
  static const String cutTip = 'Tip: on any song, tap ⋮ and choose "Cut".';
  static const String myEdits = 'My edits';
  static const String myEditsEmpty = 'Files you save will show here.';
  static const String cut = 'Cut';
  static const String cutTheSound = 'Cut the sound';
  static const String cutFromHere = 'Cut from here';
  static const String editorTitle = 'Cut editor';
  static const String fileStaysSafe = 'your file stays safe';
  static const String readingFile = 'Reading the file…';
  static const String editorCantOpen =
      "Couldn't open this file. It may be damaged or in a format the phone can't read.";
  static const String editorNoSound = 'This file has no sound to cut.';
  static const String editorTooShortFile = 'This file is too short to cut.';
  static const String editorCantPlay = "Couldn't play this part.";
  static const String editorCantJoin = "Couldn't add that file.";
  static const String wholeFile = 'Whole file';
  static const String startTypeTime = 'Start (type a time)';
  static const String endTypeTime = 'End (type a time)';
  static const String lengthLabel = 'Length';
  static const String playThisPart = 'Play this part';
  static const String startHere = 'Start here';
  static const String endHere = 'End here';
  static const String keepThisPart = 'Keep this part';
  static const String cutThisOut = 'Cut this out';
  static const String fade = 'Fade';
  static const String joinAFile = 'Join a file';
  static const String undo = 'Undo';
  static const String redo = 'Redo';
  static const String undone = 'Undone.';
  static const String redone = 'Done again.';
  static const String zoomIn = 'Zoom in';
  static const String zoomOut = 'Zoom out';
  static const String showAll = 'Show all';
  static const String ok = 'OK';
  static const String typeTimeHint = 'Type a time like 47:30 or 1:02:15';
  static String startBeforeEnd(String end) => 'Start must be before the end ($end)';
  static String endAfterStart(String start) => 'End must be after the start ($start)';
  static String jumpedTo(String t) => 'Jumped to $t';
  static String keptPart(String t) => 'Kept $t. Ready to save.';
  static String cutOutPart(String t) => 'Cut out $t. Tap play to hear the join.';
  static String joinedFile(String title) => 'Added "$title" at the end.';
  static const String selectionTooShort = 'Choose a longer part (at least a tenth of a second).';
  static const String nothingWouldBeLeft = 'That would cut out everything. Choose a smaller part.';
  static const String selectionOutside = 'Choose a part inside the file.';
  static const String fadesSet = 'Fades set. You will hear them in the saved file.';
  static String volumeSet(double v) => v == 1.0 ? 'Volume back to normal.' : 'Volume set to ${(v * 100).round()}%.';
  static const String fadeAndVolume = 'Fade and volume';
  static const String fadeIn = 'Fade in at the start';
  static const String fadeOut = 'Fade out at the end';
  static String fadeSeconds(int s) => s == 0 ? 'None' : '$s s';
  static const String volumeOfResult = 'Volume';
  static const String volumeNote = 'Louder than 100% can make loud parts rough.';
  static const String leaveEditorTitle = 'Leave without saving?';
  static const String leaveEditorBody = 'Your changes will be lost. Your original file is not changed.';
  static const String leave = 'Leave';
  static const String stay = 'Stay';

  // Save the new file (S5)
  static const String saveTitle = 'Save the new file';
  static const String saveAsNew = 'Save as a new audio file';
  static const String nameLabel = 'Name';
  static const String sizeAndQuality = 'Size and sound quality';
  static const String qualitySmall = 'Small (for WhatsApp)';
  static const String qualitySmallNote = 'Clear speech, saves data';
  static const String qualityNormal = 'Normal';
  static const String qualityNormalNote = 'Good for music and talks';
  static const String qualityHigh = 'High';
  static const String qualityHighNote = 'Best sound, bigger file';
  static const String fitWhatsappStatus = 'Make it fit WhatsApp Status';
  static const String fitWhatsappStatusNote = 'Keeps only the first 90 seconds';
  static const String savedWhere = 'Saved in Music › MICBOL Player. Your original file is not changed.';
  static const String savedWhereOld = 'Saved in the app\'s own folder. Your original file is not changed.';
  static const String saving = 'Saving your file…';
  static const String keepAppOpenWhileSaving =
      'You can leave the app: saving goes on, and a notification tells you when it is ready.';
  static String aboutLeft(String t) => 'About $t left';
  static const String saved = 'Saved';
  static const String shareToWhatsapp = 'Share to WhatsApp';
  static const String share = 'Share';
  static const String playIt = 'Play it';
  static const String done = 'Done';
  static const String noWhatsapp = "WhatsApp isn't on this phone. Use Share instead.";
  static const String shareFailed = "Couldn't share this file.";
  static const String storageFull =
      'Your phone is full. Delete some videos or photos you no longer need, or choose "Small", then try again.';
  static const String saveFailed = "Couldn't save the new file. Please try again.";
  static String lengthIsOff(String got, String wanted) =>
      'The new file is $got long (expected $wanted). The original file may be damaged in places.';
  static const String removeFromList = 'Remove from this list';
  static const String removeFromListNote = 'The file stays on your phone.';
  static const String editAgain = 'Open in the editor';

  // Set as ringtone (S5, D-29)
  static const String setAsRingtone = 'Set as ringtone';
  static const String setAs = 'Use this sound as…';
  static const String phoneRingtone = 'Phone ringtone';
  static const String notificationSound = 'Notification sound';
  static const String alarmSound = 'Alarm sound';
  static const String ringtoneAllowTitle = 'Allow changing the ringtone';
  static const String ringtoneAllowBody =
      'To change your ringtone, Android asks you to switch on "Modify system settings" for MICBOL Player. '
      'Tap Open settings, switch it on, then come back. The app changes nothing else.';
  static const String openSettings = 'Open settings';
  static const String ringtoneDone = 'Set as your ringtone';
  static const String notificationDone = 'Set as your notification sound';
  static const String alarmDone = 'Set as your alarm sound';
  static const String ringtoneNotAllowed = 'Ringtone not changed. Switch on "Modify system settings" to use this.';
  static const String ringtoneNotInLibrary = "This file can't be used as a ringtone on this phone.";
  static const String ringtoneFailed = "Couldn't change the ringtone.";

  // Open with / Share to (S6)
  static const String incomingFailed = "Couldn't open this file.";
  static const String playVideo = 'Play the video';

  // Settings → About (S7)
  static const String openNowPlaying = 'open Now playing';
  static String versionLabel(String v) => 'Version $v';
  static const String privacyTitle = 'Privacy';
  static const String privacySubtitle = 'What the app does with your files';
  static const String licencesTitle = 'Licences';
  static const String licencesSubtitle = 'Free software this app is built with';
  static const String privacyIntro = 'MICBOL Player works without internet and collects nothing about you.';
  static const List<(String, String)> privacyPoints = [
    (
      'Internet only for the voice',
      'The app uses the internet for one thing: to download the reading voice for Notes to audio, once, when you ask. '
          'Nothing you play, cut, save or write ever leaves your phone.',
    ),
    ('No tracking', 'No account, no adverts, no analytics, no crash reports.'),
    (
      'Your music and videos',
      'The app only reads them so it can list and play them. It never changes or deletes them. '
          'Cut files are always saved as new files in Music › MICBOL Player.',
    ),
    ('Notifications', 'Used for the play / pause controls, and to show a save or a notes audio being made.'),
    (
      'Modify system settings',
      'Asked only if you choose "Set as ringtone", and used only to change the ringtone, notification or alarm sound.',
    ),
    (
      'Files from other apps',
      'When you open or share a file to MICBOL Player, it is only played or cut — never uploaded.',
    ),
  ];

  // Phone test round 1
  static const String watchedPart = 'Watched part';
  static String itemCount(int n) => n == 1 ? '1 item' : '$n items';
  static const String favourites = 'Favourites';
  static const String addToFavourites = 'Add to Favourites';
  static const String removeFromFavourites = 'Remove from Favourites';
  static const String addedToFavourites = 'Added to Favourites';
  static const String removedFromFavourites = 'Removed from Favourites';
  static const String couldNotShare = "Couldn't share this file.";
  static const String details = 'Details';
  static const String detailName = 'Name';
  static const String detailLength = 'Length';
  static const String detailSize = 'Size';
  static const String detailType = 'Type';
  static const String detailPicture = 'Picture';
  static const String detailArtist = 'Artist';
  static const String detailAlbum = 'Album';
  static const String detailFolder = 'Folder';
  static const String detailAdded = 'Added';
  static const String goToAlbum = 'Go to album';
  static const String goToArtist = 'Go to artist';
  static const String showFolder = 'Show folder';
  static const String deleteSongTitle = 'Delete this song?';
  static const String deleteVideoTitle = 'Delete this video?';
  static String deleteBody(String title) =>
      '"$title" will be removed from your phone. This can\'t be undone. Android will ask you once more.';
  static const String deleted = 'Deleted';
  static const String couldNotDelete = "Couldn't delete this file.";
  static const String deleteNotOnThisPhone = 'Delete it in your Files app — this phone needs Android 10 or newer here.';
  static const String bookmarkRemoved = 'Bookmark removed';
  static const String removeBookmark = 'Remove this bookmark';
  static const String backToVideo = 'Back to video';
  // Now playing tool bar (phone test round 5): one short word under each icon
  static const String toolMark = 'Mark';
  static const String toolShuffle = 'Shuffle';
  static const String toolRepeat = 'Repeat';
  static const String toolRepeatAll = 'All';
  static const String toolRepeatOne = 'One';
  static const String playbackSpeed = 'Playback speed';
  static const String jumpToTime = 'Jump to time';
  static String jumpToTimeHint(String length) => length == '0:00' ? 'e.g. 47:30' : 'e.g. 47:30 (length $length)';
  static const String go = 'Go';
  static const String timeNotInFile = "That time isn't in this file.";
  static const String saveQueue = 'Save as playlist';
  static const String abOn = 'Repeating this part';
  static const String abOff = 'A-B repeat is off';
  static const String playFromStart = 'Play from the start';

  // Welcome (first start)
  static const String welcomeTitle = 'Welcome to MICBOL Player';
  static const String welcomeBody = 'Your music, videos and recordings — and a simple cutter — in one app.';
  static const String welcomePlayTitle = 'Plays almost everything';
  static const String welcomePlayBody =
      'Songs, voice notes, sermons and talks, films with subtitles. No internet needed.';
  static const String welcomeBackgroundTitle = 'Keeps playing';
  static const String welcomeBackgroundBody =
      'With the screen off or in another app, and it remembers where you stopped.';
  static const String welcomeCutTitle = 'Cut the part you want';
  static const String welcomeCutBody = 'Trim a song or voice note, save it as a new file, share it on WhatsApp.';
  static const String welcomePrivateTitle = 'Private';
  static const String welcomePrivateBody = 'No account, no adverts. Nothing leaves your phone.';
  static const String welcomeAccessNote =
      'Next, Android asks if the app may show your music and videos. Your files are only read, never changed.';
  static const String getStarted = 'Get started';

  // Notes to audio (D-37)
  static const String notesTitle = 'Notes to audio';
  static const String notesCardTitle = 'Turn your notes into audio';
  static const String notesCardBody = 'Choose a PDF or text of your reading notes. A calm voice reads them to you.';
  static const String notesIntro =
      'Choose your notes (a PDF or a text file), or paste the text. Check it, choose a voice, and the app makes an '
      'audio you can keep and listen to anytime, without internet.';
  static const String notesChoosePdf = 'Choose a PDF or text file';
  static const String notesPasteText = 'Paste text';
  static const String notesHowTo = 'How to make a good PDF from your notes';
  static const String notesMyAudio = 'My notes audio';
  static const String notesMyAudioEmpty = 'Audio you make from your notes will show here.';
  static const String voiceGetTitle = 'First, get the voice';
  static const String voiceGetBody =
      'The voice is downloaded once (148 MB). After that everything works without internet. Wi-Fi is best.';
  static const String voiceGet = 'Get the voice';
  static const String voiceGetting = 'Getting the voice…';
  static const String voiceDownloadTitle = 'Reading voice (148 MB)';
  static const String voiceReady = 'Voice ready';
  static const String voiceOnData =
      'This uses about 148 MB of data. If you are not on Wi-Fi, it may cost you data. Get it now?';
  static const String voiceGetNow = 'Get it now';
  static const String voiceRemove = 'Remove the voice (frees 148 MB)';
  static const String remove = 'Remove';
  static const String voiceRemoveAsk = 'Remove the voice? Your audio stays. You can get the voice again later.';
  static const String voiceOffline =
      "Couldn't download. Check your internet and try again — it goes on where it stopped.";
  static const String voiceStorageFull = 'Your phone is full. Free some space and try again.';
  static const String voiceFailed = "Couldn't download the voice. Please try again.";
  static const String notesCheckTitle = 'Check the text';
  static const String notesCheckHint =
      'Fix any wrong words. If a name sounds wrong, write it the way it sounds. Marks like [pause] are not read out.';
  static const String notesNameLabel = 'Name of the audio';
  static const String notesVoice = 'Voice';
  static const String notesSpeed = 'Speed';
  static const String notesSample = 'Listen to a sample';
  static const String notesSampleMaking = 'Making a sample…';
  static const String notesSampleFailed = "Couldn't make a sample.";
  static const String notesMake = 'Make the audio';
  static const String notesAddPause = 'Pause';
  static const String notesAddSlow = 'Slow';
  static const String notesAddRepeat = 'Repeat';
  static const String notesAddSection = 'New section';
  static const String notesMaking = 'Making your audio…';
  static const String notesSavingAudio = 'Putting it in your music…';
  static const String notesMakingNote =
      'This takes a while — about as long as the audio, or longer on some phones. You can leave the app: a '
      'notification tells you when it is ready.';
  static const String notesReady = 'Your audio is ready';
  static const String notesReadyNote = 'Saved in Music › MICBOL Player, and in My notes audio.';
  static const String notesNothing = 'There are no words to read in this text.';
  static const String notesNoVoice = 'The voice is missing. Get the voice first.';
  static const String notesFailed = "Couldn't make the audio. Please try again.";
  static const String notesNoText =
      "This PDF has no text to read — it is probably photos of pages. Use the prompt in the guide to turn it into text first.";
  static const String notesLocked = 'This PDF is locked with a password.';
  static const String notesUnreadable = "Couldn't read this file.";
  static const String notesTooBig = 'This file is too big.';
  static const String notesPasteHint = 'Paste or type your notes here';
  static const String notesUse = 'Use this text';
  static String notesLength(String length, int words) => 'About $length of audio · $words words';
  // Notes folders and parts (phone test round 4)
  static const String notesDefaultName = 'My notes';
  static String notesPartName(String title, int n) => '$title (Part $n)';
  static String notesPartOf(String title, int part, int parts) => '$title · part $part of $parts';
  static const String notesFolders = 'My folders';
  static const String notesFoldersEmpty =
      'Make a folder for each topic or series, for example "An enemy called average". Its audios are numbered 1, 2, 3 …';
  static const String notesNewFolder = 'New folder';
  static const String notesFolderName = 'Name of the folder';
  static const String notesFolderNameHint = 'e.g. An enemy called average';
  static const String notesCreate = 'Make it';
  static const String notesChooseFolder = 'Which folder?';
  static const String notesChooseFolderHint = 'Your audio is kept in this folder, numbered in order.';
  static String notesFolderInfo(int count, String length) =>
      count == 0 ? 'Empty' : '$count ${count == 1 ? 'audio' : 'audios'} · $length';
  static const String notesOtherAudio = 'Audio without a folder';
  static const String notesFolderEmpty = 'No audio here yet. Add your notes: each one becomes the next audio.';
  static const String notesAddNotes = 'Add notes';
  static const String notesPlayAll = 'Play all';
  static const String notesRenameFolder = 'Rename the folder';
  static const String notesRemoveFolder = 'Remove the folder';
  static const String notesRemoveFolderAsk =
      'Remove this folder from the list? Its audio stays on your phone and under "Audio without a folder".';
  static String notesInFolder(String folder) => 'Folder: $folder';
  static String notesWillSplit(int parts) =>
      'This is long, so it will be made as $parts parts of about 5 minutes (Part 1, Part 2 …).';
  static String notesPartsReady(int parts, String length, String folder) => '$parts parts · $length · in "$folder"';
  static String notesOneReady(String title, String length, String folder) => '$title · $length · in "$folder"';
  static const String notesOpenFolder = 'Open the folder';
  static String notesMakingPart(int part, int parts) => 'Part $part of $parts';
  static const String notesReadingFile = 'Reading your notes…';
  static const String notesPdfShort = 'PDF or text';
  static const String notesWaitForIt = 'One audio is being made. Add the next notes when it is ready.';
  static const String choose = 'Choose';
  static const String change = 'Change';

  // Side menu (phone test round 4)
  static const String menuOpen = 'Open the menu';
  static const String menuTagline = 'Play, cut and make audio — no internet needed';
  static const String menuPlay = 'Play';
  static const String menuMake = 'Make';
  static const String menuApp = 'App';
  static const String menuSearchMusic = 'Search music';
  static const String menuSearchVideos = 'Search videos';
  static const String menuCutAudio = 'Cut a song or recording';
  static const String menuMyClips = 'My cut audio';
  static const String menuNotes = 'Notes to audio';
  static const String menuNotesGuide = 'Make a PDF from your notes';
  static const String menuFooter = 'Works offline · collects nothing';

  static const String guideTitle = 'Make a good PDF from your notes';
  static const String guideStep1 =
      '1. Take clear photos or screenshots of your notes (good light, one page at a time).';
  static const String guideStep2 =
      '2. Open an AI chat app like Gemini or ChatGPT (the free versions work). Add your photos and paste the prompt below.';
  static const String guideStep3 =
      '3. Copy the text it gives you. Paste it here with "Paste text", or save it as a PDF and choose the PDF.';
  static const String guidePrompt = 'The prompt';
  static const String guideCopy = 'Copy the prompt';
  static const String guideCopied = 'Prompt copied. Paste it in your AI chat.';
  static const String guideSend = 'Send to Gemini or ChatGPT';
  static const String guideMarks = 'Marks for pauses';
  static const String guideMarksNote =
      'The app also pauses by itself: a short breath after each sentence, longer between paragraphs and around titles.';
  static const String guidePrivacy =
      'Your photos go to the AI app you choose, not to MICBOL Player. The audio is made on your phone.';

  // ---- MICBOL Player Plus: video downloader (D-40; only in the Plus edition) ----------------------------------------
  static const String dlTitle = 'Download videos';
  static const String dlLinkHint = 'Paste a link from YouTube, Facebook, TikTok …';
  static const String dlPaste = 'Paste';
  static const String dlFind = 'Find';
  static const String dlClear = 'Clear';
  static const String dlNoLink = 'No link found. In the video app tap Share → Copy link, then paste it here.';
  static const String dlSiteAuto = 'Any site';
  static const String dlMoreSites = 'More sites';
  static String dlSwitched(String site) => 'This is a $site link, so the app uses $site.';
  static String dlExample(String example) => 'Link looks like: $example';
  static const String dlPreparing = 'Getting the downloader ready… (the first time takes a little longer)';
  static const String dlUpdating = 'Getting the newest downloader…';
  static const String dlReading = 'Reading the link…';
  static const String dlRetrying = 'Trying another way…';
  static const String dlVideo = 'Video';
  static const String dlSound = 'Sound only';
  static const String dlRecommended = 'Recommended';
  static const String dlPicture = 'Picture';
  static const String dlThisVideo = 'This video only';
  static String dlWholeList(int? n) => n == null ? 'Whole list' : 'Whole list ($n)';
  static String dlListInfo(int n) => n == 1 ? '1 video' : '$n videos';
  static const String dlItems = 'Which ones';
  static const String dlItemsHint = 'All — or e.g. 1-5, 8, 10-';
  static const String dlPart = 'Only a part of it';
  static const String dlFrom = 'From';
  static const String dlTo = 'To';
  static const String dlTimeHint = '1:05:09';
  static const String dlTimeWrong = 'Write a time like 5:30 or 1:05:09';
  static const String dlTimeOrder = '"To" must be after "From"';
  static const String dlMore = 'More options';
  static const String dlPhoneFriendly = 'Phone-friendly MP4';
  static const String dlPhoneFriendlySub = 'Plays on every phone and shares on WhatsApp';
  static const String dlSubtitles = 'Subtitles';
  static const String dlSubtitlesSub = 'Adds subtitles when the video has them';
  static const String dlSubtitleLangs = 'Languages (e.g. en, fr, yo)';
  static const String dlSoundFormat = 'Sound format';
  static const String dlNoTools =
      'On this phone the sound is kept as the site gives it (M4A or Opus), and videos are saved whole.';
  static const String dlSoundSize = 'Sound size';
  static const String dlCover = 'Video picture as cover';
  static const String dlSpeedLimit = 'Speed limit';
  static const String dlNoLimit = 'No limit';
  static String dlKbs(int kb) => kb >= 1000 ? '${kb ~/ 1000} MB/s' : '$kb KB/s';
  static const String dlNames = 'File names';
  static const String dlShortNames = 'Short';
  static const String dlFullNames = 'Whole title';
  static const String dlAdvanced = 'Advanced';
  static const String dlCommand = 'The command (as on a computer)';
  static const String dlExtra = 'Extra yt-dlp options';
  static const String dlExtraHint = 'e.g. --embed-chapters';
  static String dlRefused(List<String> o) => 'Not allowed here: ${o.join(', ')}';
  static const String dlCopy = 'Copy command';
  static const String dlCopied = 'Command copied';
  static const String dlDownload = 'Download';
  static String dlDownloadSize(String size) => 'Download · about $size';
  static const String dlAdded = 'Added to your downloads';
  static const String dlRightsNote =
      'Download only what you may keep: your own videos, free-to-share ones, or with the owner\'s permission.';
  static const String dlDownloads = 'Downloads';
  static const String dlEmpty =
      'Videos you download show here. They are saved in Movies › MICBOL Player › Downloads (sound in Music).';
  static const String dlQueued = 'Waiting for the one before';
  static const String dlWaiting = 'Trying again in a moment…';
  static String dlTry(int n) => 'Try ${n + 1}';
  static const String dlDone = 'Saved';
  static String dlPartly(int n) => n == 1 ? '1 saved — some couldn\'t be downloaded' : '$n saved — some couldn\'t be downloaded';
  static String dlSavedCount(int n) => n == 1 ? '1 file saved' : '$n files saved';
  static const String dlFailed = 'Not downloaded';
  static const String dlStopped = 'Stopped';
  static String dlItemOf(int i, int n) => '$i of $n';
  static String dlLeft(String time) => '$time left';
  static const String dlStop = 'Stop';
  static const String dlRetry = 'Try again';
  static const String dlRemove = 'Remove from the list';
  static const String dlPlay = 'Play';
  static const String dlClearDone = 'Clear finished';
  static const String dlDetails = 'Details';
  static const String dlUpdate = 'Update the downloader';
  static String dlVersion(String? v) => v == null ? 'Downloader: not started yet' : 'Downloader version $v';
  static const String dlUpToDate = 'You already have the newest downloader.';
  static const String dlUpdated = 'The downloader is now the newest one.';
  static const String dlUpdateFailed = 'Couldn\'t update. Check the internet and try again.';
  static const String dlHowTitle = 'How to download';
  static const String dlAboutTitle = 'About MICBOL Player Plus';
  // GPL-3.0 (D-40): the app must say it is free software and where its source code is.
  static const String dlAbout =
      'MICBOL Player Plus is free software under the GNU General Public License, version 3 (GPL-3.0). '
      'You may share it and change it under that licence; it comes with no warranty.\n\n'
      'Source code: github.com/bolajigr8/micbol-player-plus\n'
      'New versions: micbolplayerplus.micbol.org\n\n'
      'The downloader uses yt-dlp, youtubedl-android and FFmpeg.';
  static const String dlLicences = 'Licences';
  static const String dlHow =
      '1. In YouTube, Facebook, TikTok, Instagram or X open the video.\n'
      '2. Tap Share → MICBOL Player Plus (or Copy link and paste it here).\n'
      '3. Choose Video or Sound only and the size, then Download.\n'
      'Downloads go on when you leave the app. A stopped download goes on where it stopped when you try again.';

  // Why the app recommends a choice
  static const String dlWhyLongTalk = 'Long video: sound only is about 10 times smaller.';
  static const String dlWhySoundSite = 'A music site: sound only.';
  static const String dlWhyMobile = 'You are on mobile data: a smaller picture saves data.';
  static const String dlWhyWifi = 'You are on Wi-Fi: a good picture.';
  static const String dlWhyShort = 'Short clip: a sharp picture costs little.';
  static const String dlWhyBigList = 'Big list: a smaller size saves a lot of data.';
  static const String dlWhyNoSpace = 'Not enough space on the phone for this. Choose smaller or free some space.';
  static const String dlWhyLowSpace = 'Little space will be left on the phone after this.';
  static const String dlWhySkipped = 'Some videos in this list are private or deleted. They are skipped.';
  static const String dlWhyLoginSite = 'Only public posts can be downloaded from this site.';
  static const String dlWhyOffline = 'No internet right now.';

  // Why a download failed (the app first tries to fix it by itself)
  static const String dlErrNetwork =
      'The internet stopped. Check your data or Wi-Fi and tap Try again — it goes on where it stopped.';
  static const String dlErrBusy = 'The site got too many requests. Wait a few minutes and try again.';
  static const String dlErrBot =
      'YouTube wants to check that you are a person. Wait a while, or try again on another network (e.g. Wi-Fi).';
  static const String dlErrRefused = 'The site refused the download. Try again later or choose another size.';
  static const String dlErrFormat = 'This size isn\'t available. Choose another size.';
  static const String dlErrJoin = 'Couldn\'t put the picture and sound together. Try Sound only or another size.';
  static const String dlErrExtras = 'Couldn\'t add the subtitles or the cover picture. Try again without them.';
  static const String dlErrChanged =
      'This site changed and the downloader can\'t read it yet, even after updating. Try again tomorrow.';
  static const String dlErrUnsupported =
      'This link isn\'t a video page the downloader knows. Open the video itself and copy its link.';
  static const String dlErrPrivate = 'This video is private. Only people the owner chose can see it.';
  static const String dlErrLogin = 'This can only be seen after logging in, so it can\'t be downloaded here. Public posts work.';
  static const String dlErrAge = 'This video has an age check, so it can\'t be downloaded here.';
  static const String dlErrCountry = 'This video isn\'t available in your country.';
  static const String dlErrRemoved = 'This video was removed, or the link is wrong.';
  static const String dlErrLive = 'This is live right now. Download it after it ends.';
  static const String dlErrUpcoming = 'This hasn\'t started yet. Try again after it starts and ends.';
  static const String dlErrMembers = 'This video is only for paying members of the channel.';
  static const String dlErrPaid = 'This video must be bought or rented first.';
  static const String dlErrProtected = 'This video is protected and can\'t be downloaded.';
  static const String dlErrFull = 'The phone is full. Free some space and try again.';
  static const String dlErrNothing = 'Nothing was downloaded. Try another size.';
  static const String dlErrNotReady = 'The downloader couldn\'t start. Close the app, open it again and try again.';
  static const String dlErrUnknown = 'Couldn\'t download this. Try again, or tap Details to see why.';
}
