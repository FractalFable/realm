-- What the venue can ask in a quiz.
CREATE TABLE trivia_questions (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  position bigint GENERATED ALWAYS AS IDENTITY,
  question localized_text NOT NULL,
  -- A list of localized texts.
  answers jsonb NOT NULL CHECK (
    jsonb_typeof(answers) = 'array'
    AND jsonb_array_length(answers) BETWEEN 2 AND 4
  ),
  -- The place of the right answer, from 0.
  correct integer NOT NULL,
  -- NULL if no quiz had it yet.
  last_asked_at timestamptz,
  CHECK (correct >= 0 AND correct < jsonb_array_length(answers))
);

-- A quiz: the one that is on, or the last one.
CREATE TABLE trivia_games (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  phase text NOT NULL DEFAULT 'lobby'
    CHECK (phase IN ('lobby', 'question', 'reveal', 'finished')),
  -- The question it is at, from 1, or 0 in the lobby.
  number integer NOT NULL DEFAULT 0 CHECK (number >= 0),
  -- When it came to this phase of this question. Answers count from here.
  phase_at timestamptz NOT NULL DEFAULT now(),
  -- How long tables have for each question.
  seconds integer NOT NULL CHECK (seconds > 0),
  CHECK ((number = 0) = (phase = 'lobby'))
);

-- Only one can be on.
CREATE UNIQUE INDEX trivia_games_one_open_idx ON trivia_games ((true))
  WHERE phase <> 'finished';

-- The questions of a quiz, copied, so that admins can change theirs meanwhile.
CREATE TABLE trivia_rounds (
  game_id uuid NOT NULL REFERENCES trivia_games (id) ON DELETE CASCADE,
  number integer NOT NULL CHECK (number > 0),
  question_id uuid REFERENCES trivia_questions (id) ON DELETE SET NULL,
  question localized_text NOT NULL,
  answers jsonb NOT NULL,
  correct integer NOT NULL,
  PRIMARY KEY (game_id, number)
);

CREATE INDEX trivia_rounds_question_id_idx ON trivia_rounds (question_id);

-- The tables that play. Each is a team.
CREATE TABLE trivia_teams (
  game_id uuid NOT NULL REFERENCES trivia_games (id) ON DELETE CASCADE,
  table_id uuid NOT NULL REFERENCES venue_tables (id) ON DELETE CASCADE,
  PRIMARY KEY (game_id, table_id)
);

CREATE INDEX trivia_teams_table_id_idx ON trivia_teams (table_id);

-- The first answer of each table to each question.
CREATE TABLE trivia_answers (
  game_id uuid NOT NULL,
  number integer NOT NULL,
  table_id uuid NOT NULL,
  answer integer NOT NULL CHECK (answer >= 0),
  -- 0 if it is wrong.
  points integer NOT NULL CHECK (points >= 0),
  PRIMARY KEY (game_id, table_id, number),
  FOREIGN KEY (game_id, table_id)
    REFERENCES trivia_teams (game_id, table_id) ON DELETE CASCADE,
  FOREIGN KEY (game_id, number)
    REFERENCES trivia_rounds (game_id, number) ON DELETE CASCADE
);

CREATE INDEX trivia_answers_round_idx ON trivia_answers (game_id, number);
