# Cara

Cara is a private period tracker. Log a period, see what’s coming up and compare cycles without creating an account. Cycle records stay in an encrypted database on your device.

## A look at the next version

These Android development screenshots use fictional dates. The current store version may look different.

| Today | Cycle analysis | Estimated fertile days |
| :---: | :---: | :---: |
| [<img src="docs/screenshots/home.png" alt="Today’s cycle day, next period and estimated fertile window" width="250">](docs/screenshots/home.png) | [<img src="docs/screenshots/charts.png" alt="Phase rings and a comparison of the current and previous cycle" width="250">](docs/screenshots/charts.png) | [<img src="docs/screenshots/fertile.png" alt="Estimated fertile days highlighted across a week" width="250">](docs/screenshots/fertile.png) |

| Start a period | Cycle history | On-device reminders |
| :---: | :---: | :---: |
| [<img src="docs/screenshots/start.png" alt="Choose a start date and flow" width="250">](docs/screenshots/start.png) | [<img src="docs/screenshots/trend.png" alt="Bar chart of six completed cycles" width="250">](docs/screenshots/trend.png) | [<img src="docs/screenshots/reminders.png" alt="Optional reminders for a period, fertile window and daily check-in" width="250">](docs/screenshots/reminders.png) |

[Browse all 28 Android screenshots](docs/screenshots/README.md) · [Explore the development branch](https://github.com/Digital-Disconnections-LTD/cara/tree/ui/period-tracking)

Start or end a period from the calendar. To correct an entry, tap a logged day or use **Edit dates**. **Insights** shows recent trends and estimated dates. Fertility estimates cannot confirm ovulation and should not be used for contraception.

## Privacy and security

Tracking and reminders work offline. You can choose PIN-only access or enable biometrics. The optional duress PIN in the development version permanently erases local Cara data when entered on the lock screen. **There is no confirmation prompt.** Backups, files you’ve shared and app store records can remain outside Cara.

## Run the app

Cara uses Flutter, Riverpod, Drift, SQLCipher and custom ocean shaders. For the screens above, check out the development branch and generate the database and model files before running the app.

```sh
git switch ui/period-tracking
flutter pub get
dart run build_runner build --force-jit
flutter run
```

## License

MIT
