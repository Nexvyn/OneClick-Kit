# Debloat list

What the **Debloat** option removes or turns off after a fresh install, and why.
Each item has one of four marks:

| Mark | Meaning |
|---|---|
| **Yes** | Starts ticked `[x]`: done by default. Safe, and nobody needs it. |
| **Ask** | Starts unticked `[ ]`: kept by default. Useful to some people. |
| **No** | Not done. Too risky, not bloat, or can't be done reliably by a script. |
| **Never** | Protected. The script refuses to touch it. |

The script shows every Yes and Ask item it finds in one numbered list, with the starting ticks. Type numbers to switch items on or off (for example `3 7 10-12`), `A` to switch all on, `N` to switch all off, or press Enter to go with the list as shown. Scripts and unattended runs (`-Auto` on Windows, `--auto` on Linux) use the starting ticks and ask nothing.

Before any change on Windows, the script:

- creates a System Restore point;
- saves every setting's old value to `%LOCALAPPDATA%\OneClickKit\debloat-backup-<date>.json`, so `debloat --undo` can put them back;
- writes a log next to the backup.

Removed Store apps can be reinstalled from the Microsoft Store.

Useful apps are never removed: Calculator, Notepad, Paint, Photos, Snipping Tool, Terminal, Camera, Clock, Sound Recorder, media players, LibreOffice and file managers.

---

## Windows 10 and 11

### Microsoft apps

| App | Package | Mark | Why |
|---|---|---|---|
| Clipchamp | Clipchamp.Clipchamp | Yes | Promo video editor |
| Solitaire Collection | Microsoft.MicrosoftSolitaireCollection | Yes | Ads inside |
| Microsoft News | Microsoft.BingNews | Yes | Feed of ads and news |
| Bing Finance, Sports, Travel | Microsoft.BingFinance, .BingSports, .BingTravel | Yes | Old feed apps |
| Bing Search app | Microsoft.BingSearch | Yes | Pushes Bing |
| Microsoft 365 hub | Microsoft.MicrosoftOfficeHub | Yes | Office sales page |
| Teams (personal) | MicrosoftTeams, MSTeams | Yes | Starts with Windows. Work Teams is a separate install |
| People | Microsoft.People | Yes | Unused contacts app |
| Tips / Get Started | Microsoft.Getstarted | Yes | Tips and promotions |
| Get Help | Microsoft.GetHelp | No | Some troubleshooters open it |
| Feedback Hub | Microsoft.WindowsFeedbackHub | Yes | Asks for feedback |
| Family | MicrosoftCorporationII.MicrosoftFamily | Yes | Promo for family accounts |
| Dev Home | Microsoft.Windows.DevHome | Yes | Discontinued by Microsoft |
| 3D Builder, 3D Viewer, Print 3D | Microsoft.3DBuilder, .Microsoft3DViewer, .Print3D | Yes | Old 3D apps |
| Paint 3D | Microsoft.MSPaint | Yes | Old. The normal Paint is Microsoft.Paint and is kept |
| Mixed Reality Portal | Microsoft.MixedReality.Portal | Yes | Only for VR headsets |
| Cortana | Microsoft.549981C3F5F10 | Yes | Discontinued |
| Skype | Microsoft.SkypeApp | Yes | Discontinued |
| Paid Wi-Fi, Messaging, Mobile Plans, Wallet | Microsoft.OneConnect, .Messaging, .Wallet, Microsoft.MicrosoftMobilePlans | Yes | Old, unused |
| Copilot app | Microsoft.Copilot, Microsoft.Windows.Ai.Copilot.Provider | Yes | Also turned off by setting below |
| Maps | Microsoft.WindowsMaps | Ask | Some people use offline maps |
| Weather | Microsoft.BingWeather | Ask | Useful to some |
| To Do | Microsoft.Todos | Ask | Useful to some |
| Movies and TV | Microsoft.ZuneVideo | Ask | Plays videos |
| Outlook (new) | Microsoft.OutlookForWindows | Ask | Needed if you use Outlook mail |
| Phone Link | Microsoft.YourPhone, MicrosoftWindows.CrossDevice | Ask | Needed to link an Android or iPhone |
| Journal, Whiteboard | Microsoft.MicrosoftJournal, Microsoft.Whiteboard | Ask | Pen users use them |
| Power Automate | Microsoft.PowerAutomateDesktop | Ask | Some automate tasks with it |
| PC Manager | Microsoft.MicrosoftPCManager | Ask | Duplicates built-in tools |
| OneDrive | winget Microsoft.OneDrive | Ask | Needed if you sync files |
| Xbox apps | Microsoft.GamingApp, .XboxApp, .XboxGamingOverlay, .XboxGameOverlay, .XboxSpeechToTextOverlay, .Xbox.TCUI | Ask (only if you do not play PC games) | Games need them |
| Xbox Identity Provider, Gaming Services | Microsoft.XboxIdentityProvider, Microsoft.GamingServices | No | Many games break without them |
| Microsoft Edge | Microsoft.Edge | Ask, with a warning | Windows only allows it in Europe (EEA). Elsewhere uninstall fails or Windows puts it back. If removal fails, the script says so and moves on |
| Edge WebView2 Runtime | Microsoft.EdgeWebView2Runtime | Never | Many apps need it, including Teams, Office and Tauri apps |

### Third-party promo apps

Only promo apps that come preinstalled are removed. If you install the same app yourself, it is not touched.

| App | Mark | Why |
|---|---|---|
| Candy Crush (Saga, Soda), Bubble Witch, FarmVille, Disney Magic Kingdoms, Asphalt, Royal Revolt, WildTangent games | Yes | Preinstalled game ads |
| Booking.com, Amazon, shopping app stubs | Yes | Preinstalled ads |
| Facebook, Instagram, TikTok, Netflix, LinkedIn, Spotify promo stubs | Ask | Many people use these. They are listed with names so you can decide |
| Trial antivirus (McAfee, Norton), trial VPNs (ExpressVPN, NordVPN), Dropbox and Adobe trials | Ask | Remove only if you have other protection. Windows Security takes over when a trial is removed |

### PC maker apps (HP, Dell, Lenovo, ASUS, Acer, MSI)

| Kind | Mark | Examples |
|---|---|---|
| Welcome, registration, tips, game bundles, app deals | Ask (each one found is shown by name) | HP JumpStart, HP Welcome, HP Documentation, Dell Customer Connect, Lenovo Welcome, Lenovo App Explorer, ASUS GiftBox, ASUS AppDeals, Acer Collection, Acer Jumpstart, MSI App Player |
| Fan, thermal, power mode, firmware, drivers, special keys, support assistant | Never | HP Support Assistant, OMEN Gaming Hub or Command Center, HP System Event Utility, Dell Command Update, Lenovo Vantage, Armoury Crate, MSI Center, AMD and NVIDIA control panels |

The script only offers OEM apps on a fixed list of promo names. It never removes an OEM app because of who made it.

### Ads and suggestions (turned off, one setting each)

All **Yes**. They change only your user's settings and can be undone.

- Start menu: ads, recommended apps, suggestions, account nags, suggested pinned apps, recently added apps, recommended files, account notifications, website recommendations (optional, see below)
- Windows installing "suggested" or sponsored apps on its own
- Lock screen: ads, tips, fun facts and widgets. Spotlight wallpaper itself stays
- Desktop: Windows Spotlight icons and tips
- Settings home page promotions, Welcome screen after updates, "Finish setting up your device"
- Tips and suggestion notifications
- Microsoft Store promo notifications
- "Get the latest updates as soon as available" preview update offers (optional)
- File Explorer: OneDrive and Microsoft 365 ads
- Search: Bing web results, search highlights, cloud content search (Microsoft account and work or school) and device search history, and the search box's Copilot
- Widgets news feed and the taskbar Widgets button
- Edge promo notifications, set by Edge policy. Edge then shows "managed by your organization". That is normal for a policy setting

Left on (No):

| Item | Mark | Why |
|---|---|---|
| Device usage categories | No | No reliable setting. Change it in Settings > Personalization > Device usage |
| Store search suggestions | No | Set in Settings > Privacy > Search |

### Data collection

| Setting | Mark |
|---|---|
| Advertising ID | Yes |
| Tailored experiences, personalized offers | Yes |
| Optional diagnostic data, set to Required only (the lowest Home and Pro allow) | Yes |
| Feedback requests | Yes |
| App launch tracking (for Start suggestions) | Yes |
| Activity history | Yes |
| Typing and inking personalization data | Yes |
| Websites see your language list | Yes |
| Cloud content search (Microsoft account, work or school) | Yes |
| Device search history | Yes |
| Online speech recognition | Ask (voice typing needs it) |
| Location and Geolocation service | No (you set it per app in Settings) |
| Cloud clipboard (sync across devices) | Yes |

### AI features

| Feature | Mark |
|---|---|
| Copilot (taskbar, keyboard key, search) | Yes |
| Recall and its snapshots | Yes (turned off; on Copilot+ PCs the feature is also removed) |
| Click to Do | Yes |
| Edge Copilot sidebar | Yes |
| AI in Paint, Notepad, Photos | No (inside useful apps; turn off in each app) |

### Background activity

| Item | Mark |
|---|---|
| Edge Startup Boost, Edge running in background | Yes |
| Teams starting with Windows | Yes |
| Copilot starting with Windows | Yes |
| Xbox background game recording (Game DVR) | Yes |
| Delivery Optimization sharing updates with PCs on the internet (local network sharing stays) | Yes |
| Malicious Software Removal Tool offered through Windows Update | Yes (kept on; tiny11 blocks it, so this puts it back) |
| OneDrive, Phone Link starting with Windows | Same answer as their Ask rows above |
| Remote Desktop and Remote Assistance | Ask (only needed if someone connects to this PC) |
| Nearby Sharing and cross-device features | Ask (Phone Link and nearby sharing need them) |
| Store apps running in the background | Ask (apps such as WhatsApp then notify only while open) |
| Windows Backup syncing your settings to your Microsoft account | Ask |
| AutoPlay for USB drives and discs | Ask |
| Sharing updates with PCs on your local network | Ask (off means updates come only from Microsoft) |
| Printer, Bluetooth, Fax, Wireless display, Touch keyboard services | No (breaks hardware later, small gain) |
| Optional Windows features (Hyper-V, WSL, Sandbox) | Never. Protected: the script refuses to touch them |
| Transparency, animations | No (looks, not bloat) |

### Services

Only services that are present are changed. Each service is shown by name when found.

| Service | Mark | Why |
|---|---|---|
| Retail Demo Service | Yes | Demo mode for store displays |
| Remote Registry | Yes | Lets other PCs edit this PC's registry over the network |
| Xbox services (XblAuthManager, XblGameSave, XboxNetApiSvc, XboxGipSvc) | Ask (picked with the Xbox item) | Games need them |
| Maps Broker (MapsBroker) | Ask (picked with the Maps item) | Downloaded Maps Manager |
| Fax | Ask (picked with the Fax item) | Fax service |
| Connected User Experiences and Telemetry | No | Diagnostic data is already set to Required. Stopping it can break update and diagnostic reports |
| Connected Devices Platform | No | Used by timeline and cross-device features. Use the Nearby Sharing question instead |
| Windows Error Reporting | No | Needed to report crashes to Microsoft. Diagnostic data is already limited |
| Device Management Push Messaging services | No | Used by device management and some apps. Diagnostic data is already set to Required |
| Geolocation service | No | Set location per app in Settings |

### Optional Windows features

The script reads each feature first. Only features that are on are listed.

| Feature | Mark | Why |
|---|---|---|
| Recall | Ask | Copilot+ PCs only. Removes the feature, not only the setting |
| IIS web server, Legacy Components, DirectPlay, Work Folders client, XPS services, Internet Printing client | Ask (listed by name when found) | Old features. Developers may use IIS |
| Windows Fax and Scan | Ask | Also stops the Fax service |
| Windows Media Player Legacy | Ask | The new Media Player stays |
| Steps Recorder | Ask | Screen recording tool |
| Windows Hello Face | Ask | Needed for face sign-in |
| Hyper-V, Virtual Machine Platform, WSL, Hypervisor Platform, Containers, .NET 3.5, Windows Defender, Print to PDF, PowerShell 2, language, font and OCR packs | Never | Developers, security and basic printing need them. The script refuses to touch them |

### Storage and system

| Item | Mark | Why |
|---|---|---|
| Hibernation and hiberfil.sys (also turns off Fast Startup) | Ask | Frees a file about the size of your RAM. Fast Startup is lost, so boot is a little slower |
| Previous Windows installation (Windows.old) | Ask | Often many GB after an upgrade. You can no longer go back to the old Windows |
| Reserved storage | Ask (picking it turns it back on) | tiny11 turns it off. Windows keeps about 7 GB for safer updates |
| Unused language, handwriting and speech packs | No | The kit cannot know which languages you use |
| Thumbnail cache | No | Rebuilt slowly, small gain |
| Device encryption | No | Turn it on in Settings > Privacy & security > Device encryption. Needs supported hardware |

Clean (see the README) also empties the DirectX shader cache and temporary internet files, and runs the component store cleanup. `debloat --undo` puts back services, optional features, Windows capabilities and hibernation. It cannot bring back a deleted Windows.old or the reserved storage setting.

### Never touched on Windows

Windows Security, Windows Update, Firewall, SmartScreen, Microsoft Store and App Installer (winget), WebView2, .NET and Visual C++ runtimes, Windows Recovery, drivers, Calculator, Notepad, Paint, Photos, Snipping Tool, Terminal, Camera, Clock, media players.

---

## Linux

Linux ships much less bloat. Bundled apps such as LibreOffice, Thunderbird and media players are **No**: they are real apps. Remove them yourself if you don't want them.

| Item | Distro | Mark | How |
|---|---|---|---|
| APT news in `apt` output | Ubuntu | Yes | `pro config set apt_news=false` |
| MOTD news | Ubuntu | Yes | `ENABLED=0` in `/etc/default/motd-news` |
| Ubuntu Pro ads in apt | Ubuntu | Yes | Comes with apt_news off |
| Ubuntu Insights / Ubuntu Report data sharing | Ubuntu | Yes | Opt out with the tool that exists |
| Apport crash-report popups | Ubuntu | Ask | Disable `apport` service |
| Popularity Contest | Debian, Ubuntu | Yes | Remove package `popularity-contest` if present |
| ABRT automatic crash reporting | Fedora | Ask | `abrt-auto-reporting disabled` |
| Welcome app at login (Mint Welcome, Manjaro Hello, EndeavourOS Welcome, Zorin, Pop) | Many | Yes | Turn off its autostart only; the app stays |
| Preinstalled games (aisleriot, gnome-mines, gnome-sudoku, gnome-mahjongg, kmines, kpat) | All | Ask | Package manager remove |
| CUPS, Avahi, Bluetooth, ModemManager services | All | No | Breaks printing, network discovery or Bluetooth later |
| Docker, databases, web servers | All | No | Not preinstalled bloat; you installed them |
| Desktop extensions, widgets, applets | All | No | Personal choice; change them in your desktop's settings |
| Orphan packages, unused Flatpak runtimes, old Snap revisions, package caches, old kernels | All | Already in **Clean** | Clean keeps the running kernel and one fallback |

---

## Not covered

- **macOS, BSD, ChromeOS, Android:** the kit supports Windows and Linux only.
- **Profiles** (Gaming, Privacy, Minimal and so on): instead, the "Ask" questions cover these cases. For example, if you play PC games, do not pick the Xbox item.
- **Kernel tuning:** not debloating.

## Sources

- [Win11Debloat default settings](https://github.com/Raphire/Win11Debloat/wiki/Default-Settings)
- [Microsoft: privacy settings for recommendations and offers](https://support.microsoft.com/en-gb/windows/privacy/privacy-settings-for-recommendations-offers-in-windows-11)
- [Microsoft: WebView2 distribution](https://learn.microsoft.com/microsoft-edge/webview2/concepts/distribution)
- [Microsoft: policy-based inbox app removal](https://learn.microsoft.com/en-us/windows/configuration/policy-based-inbox-app-removal/policy-based-inbox-app-removal)
- [Ubuntu: unnecessary packages](https://documentation.ubuntu.com/security/common-mistakes/unnecessary-packages/)
- [Ubuntu Insights](https://discourse.ubuntu.com/t/ubuntu-insights-how-telemetry-is-changing-on-ubuntu-desktop/73442/)
- [ArchWiki: system maintenance](https://wiki.archlinux.org/title/System_maintenance)
