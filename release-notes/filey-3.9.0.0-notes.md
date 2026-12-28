## What's new in filey 3.9.0

### Daily shows sort in the order they aired
Shows that TVmaze.com numbers by calendar year, such as Days of Our Lives, now get the air date first in the new name, and the season and episode number last:

`Days of Our Lives 2016-03-17 Ep. #12804 S51E126.mkv`

- A file with only a season and episode number, such as `Days.of.Our.Lives.S51E126.720p.mkv`, now gets its air date and episode name too. filey works out the date by counting from the day the season began.
- The dates the seasons began are in `seasons.txt`, in filey's settings folder. Days of Our Lives, seasons 51 to 61, is built in. You can add other shows, a season a line: `Show,1,2024-09-02`
- filey never adds a season and episode number that a file's name doesn't have.
- **Changed from 3.8.0**, which put the number first (`Days of Our Lives S53E111 2018-03-01 Ep. #13289.mkv`). Files named that way get the new order the next time you rename them with filey.

Other shows are named as before.

### Also
- Episode numbers with an extra zero are now standardized: `S52E003` becomes `S52E03`.
- The Readme has a new section on features that were considered and rejected, and why.

The changes are in both the Linux and Windows builds.
