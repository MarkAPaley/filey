## What's new in filey 3.8.0

### Daily shows, such as Days of Our Lives
filey now understands files named by the date an episode aired, and can find shows that epguides.com doesn't list.

- A date in the file name, such as `2016-06-07` or `2016.07.06`, is read as the air date. It is written as `2016-06-07` in the new name. A date that could be read two ways is left alone.
- `S53 E111`, `51x152` and `51e151` are now read as season and episode numbers.
- When a file has both a number and a date, both are kept: `Days of Our Lives S53E111 2018-03-01 Ep. #13289.mkv`.

### Look up shows on TVmaze.com
When no show in filey's list has the title in a file's name, filey can look for it on [TVmaze.com](https://www.tvmaze.com/). It asks you first, and sends TVmaze only the show's title. When it finds the show, it asks again before adding it to your shows.

- Shows that TVmaze numbers by calendar year, as many daily shows are, are matched by air date. Their files need a date in the name to get an episode name.
- filey also gets a show's episodes from TVmaze.com when its epguides.com page can't be downloaded or read, if you have allowed TVmaze.
- You can turn this on or off with Settings > Look up other shows on TVmaze.com.

### Your own shows are kept
Shows you add on the AllShows tab, and those you accept from TVmaze.com, are now also saved in `myshows.txt`, in filey's settings folder. If SHOWS.DBF is deleted or rebuilt, filey puts them back.

### Also
- Long episode lists are added to EPS.DBF much faster: 1,000 episodes that took about 9 seconds now take a tenth of a second.
- When an episode isn't found online, the show's title in the new name is capitalised the same way for every file.
- On Windows, long messages no longer lose their last line.

The changes are in both the Linux and Windows builds.
