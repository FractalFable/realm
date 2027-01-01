# Corsair: Tournaments

[On a server](#on-a-server) between people, or [against bots](#against-bots) on one device. Both follow the same rules.

## On a Server

Players of one server sign up with a deck, and the host starts. Everybody plays the Swiss rounds, and the best go on to a bracket. The rules follow the published rules for organized play of real card games.

- **Rules (`packages/corsair_core/lib/src/tournament/`)**: `Tournament` is the whole state and can be saved after every step. `TournamentRules` turns one into the next; a step that is not possible returns the same. It knows only numbers of players. Neither reads a clock or makes its own random numbers.
  - **Swiss rounds**: one game each. 2 players play 1 round, up to 8 play 3, up to 16 play 4, and so on (`swissRoundsFor`). `pairSwiss` pairs at random among those with as many points, nobody twice as long as that is possible, and gives the bye to somebody at the bottom who has had none.
  - **Standings (`standingsOf`)**: points (3 for a win or a bye), then the win rate of the opponents (without byes, never less than a third), then that of their opponents, then the lot.
  - **Bracket**: two of three games. By default none for up to 8 players, then the best 2, 4, or 8 (`bracketSizeFor`); the host can choose another size. The higher seed says who goes first, then the loser of the last game. In the Swiss rounds it is chance.
  - **Getting ready**: a game starts once both are ready. Whoever is not after `timeToGetReady` loses it, and is out after `gamesToMiss` of them in a row. If neither is, both lose, or in the bracket the higher seed goes on.
  - **Time**: `gameTime` after its start, a game has `lastTurns` more turns, for at most `lastTurnsTime`. Then `winnerOnTime` decides: more Life, more cards in the deck, more Characters, or else chance. There are no draws.
- **Server (`apps/corsair_server/lib/src/tournaments/`)**: `tournaments.tournament_jsonb` is the `Tournament`, `tournament_players` has the decks and says who has which number. Every change goes through `TournamentService._change`, after `MatchRepository.lockStarts` and under the lock of the row: it counts the matches that are over, does what was asked for, takes out who can no longer play, and starts what is due. So a result counts once, whatever fails in between. `tick` does this every 3 seconds, and ends the matches of players who are out (`listLost`). `open` gives everybody the whole time again after a restart; before it, nothing is counted.
  - Nobody is in two open tournaments, or hosts two. One that nobody starts is cancelled after 7 days.
  - Matches have the mode `tournament`: no coach, no rematch, and no change of ratings, but they count as won and lost. `matches.ends_at` and `last_turn` hold the time, which `MatchService.enforceTime` checks, and `submitAction` ends the match with the move that ends the last turn (`EndReason.roundTime`).
  - `GET /api/v1/tournaments` lists them with all about the player's own, `POST /api/v1/tournaments` opens one, `/get` fetches one, and `/act` does a `TournamentAct`. Each act can be sent again; getting ready names the round and the game, so a late one does nothing. `CorsairLiveEvents.tournamentsChanged` says when to ask again.
  - Nobody is told what others play: replays of its matches (`matches.tournament_id`) come only once it is over. Player numbers are never given to somebody else (`last_number`).
- **App (`packages/corsair_tournaments`)**: `TournamentsCubit` lives as long as the app. It asks again when the server says that something changed, and every 15 seconds while the player is in a tournament. It opens the match for which the player was ready, wherever they are, and `TournamentNotice` on every page says when they have to get ready. A match that went on before the app opened is only opened when the player says so. While they are in a tournament that goes on, a new version of the app waits.
- **Table**: `TableActive.gameDeadline` shows the time of the game below the time of the turn, and then how many turns are left and how long those may take.

## Against Bots

- **Rules (`bot_tournament.dart` in `corsair_core`)**: `BotTournament` is the whole state: everybody's name and deck, and the `Tournament`. The person is number 0. `BotTournamentRules` turns one into the next. Bots are ready at once and time stands still, so nobody is late and games have no time limit. The bots play the legal decks that the cards bring (`CardCatalog.starterDecks`), each once before one comes twice, and everybody sees who plays what.
  - The seed of a game follows from that of the tournament, so it is the same after a reload, and a result can come twice or in any order. In the bracket, the seed also lets the right player say whether they go first.
- **`BotTournamentCubit`** keeps it on the device after each game (`bot_tournament` in `AppStorage`), and always changes what is kept there, so that two tabs add up. It lives as long as the app: the bots play their games for real (`MatchPair.isSingle`) on up to three other threads, whatever page is open. A game that does not end or that fails is decided by chance, or it would hold up everybody.
  - If the cards change and a deck is no longer legal, nothing goes on until the person has decided. Nobody is taken out by themselves, because other cards can be there for a moment only, such as while the app starts.
- **Page (`/tournaments/bots`)**: `BotTournamentScreen`, made of the same panels. The games are on `ModeMatchScreen` in the slot `botTournament`, and count for the win rates like other matches against the bot.
