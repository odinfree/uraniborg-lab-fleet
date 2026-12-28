# OPSEC

A public description of a private cluster is a map. This page says what this repository keeps off the map, and how to check your own before you publish.

## The rule

Describe roles and methods. Leave out anything that identifies a machine, a person or a place, and anything an attacker could use as a starting point.

## What stays out

| Kind | Examples | Why |
|---|---|---|
| Names | Host names, user names, lane names, project names | They are what an attacker searches for, and they link accounts to each other |
| Addresses | Private and overlay addresses, hardware addresses, ports of your services, names of your networks | They tell someone exactly where to knock |
| Places | Country, city, address, time zone | Hardware worth stealing should not come with directions |
| Inventory | Exact models, counts, totals, serial numbers, prices | It tells a thief what is there and what it is worth |
| Versions | The exact release of each service you run | It tells an attacker which known flaws apply |
| Secrets | Keys, tokens, passwords, certificates, the files that hold them | Obvious, and still the most common leak |
| Paths | Personal folders and the layout of your disks | They contain user names and show where the valuable data is |
| Routines | Clock times of backups and maintenance, when nobody is watching | They say when to act |
| Work | Private projects, data and results | They are not yours to publish by accident |

## Generic on purpose

The examples in this repository use placeholders in angle brackets. Do not read any number in an example as a fact about this lab.

Where a choice is security-relevant, the guide shows a common option. That option is not necessarily the one running in this lab. Do not read the examples as an inventory.

If you copy this approach, say so in your own repository, as this page does. A reader should know that the guide is a guide.

## Before you publish

1. **Run the checker.** It looks for addresses, personal folders, email addresses, keys, tokens, private host names and words about places.

   ```bash
   scripts/opsec-check.sh .
   ```

2. **Add your own names.** Put them in a file outside the repository, one pattern per line, and name that file in `OPSEC_DENYLIST`. A list of your private names is private too. The checker then reports where a name appears without printing the name.
3. **Read it as a stranger.** A pattern finds strings. It does not find a sentence that gives away a habit or a place. Ask someone who does not know your setup what they can infer.
4. **Check the history.** A secret that was committed and then removed is still in the repository. Publish from a fresh history if you are not sure.
5. **Check the commit data.** Each commit carries two names, two email addresses and two times with a time zone, one set for the author and one for the committer. Use an email address that hides your own, and commit in UTC. Look at every branch and tag.

   ```bash
   git log --all --format='%an <%ae> %aI | %cn <%ce> %cI'
   ```

6. **Check pictures.** Photos carry location data, and they show labels, serial numbers, screens and the surroundings. Diagrams are safer.
7. **Check logs and screenshots.** Shell prompts and window titles contain user names and host names.
8. **Check what the hosting service keeps.** The logs of automated runs stay readable after the repository becomes public. Read the old ones, or delete them, before you open it up. Look at your account page too. It can show a place and a local time.

## What the checker cannot do

It is a net with holes. It finds the patterns it knows and nothing else, so "nothing found" is not proof.

It does not understand meaning. It cannot tell that a paragraph describes your daily routine. It also cannot check anything outside the repository, such as an issue, a post or a profile page that fills in what the repository left out.

Every public statement adds to the same picture. Decide once what the picture may show, and hold every channel to it.

## If something leaked

1. Change the secret first. Removing the text comes second, because copies may exist.
2. Remove it from the history, or replace the repository.
3. Assume it was read.
