-- Ground truth for the evaluations of the explainer 6 judge campaign (2026-12-13): the 55
-- questions that failed at least once in the campaign or in the three replays of 2026-12-14.
-- Read-only. Gives the ids the assertions of new-evaluations-explainer6-judge-20261214.sql use,
-- and checks that none of the questions is already in the bank.
--
-- ROUTING: SELECT only: route 1.
--   ssh vps-agent pull text2sql-eval
--   ssh vps-agent run text2sql-eval/check-explainer6-evaluation-ids.sql

SET NAMES utf8mb4 COLLATE utf8mb4_unicode_ci;

-- 1. Already in the bank?
SELECT ID_T2S_EVALUATION, QUESTION FROM T_WC_T2S_EVALUATION
WHERE QUESTION IN ('Which actors have played Batman?', 'Who played James Bond the most times?', 'Movies where the dog dies',
  'Tom Hanks movies from the 90s', 'What is the Woody Allen movie with a bird and a snail?', 'Who played the Joker?',
  'Is there a sequel to Blade Runner?', 'Has a sequel ever won an Oscar?', 'Has a child actor ever won an Oscar?',
  'Who was the voice of Woody in Toy Story?', 'What was Scarlett Johansson''s first film?', 'French comedies from the 2000s')
   OR QUESTION_FR IN ('Séries françaises diffusées sur Netflix', 'Dans quels films Louis de Funès a-t-il joué avec ses fils ?',
  'Quel est le film le plus primé de l''histoire des Oscars ?');

-- 2. Movies by title and year.
SELECT ID_MOVIE, MOVIE_TITLE, RELEASE_YEAR, IMDB_VOTES, IS_DOCUMENTARY FROM T_WC_T2S_MOVIE
WHERE (MOVIE_TITLE, RELEASE_YEAR) IN (
  ('Titanic', 1997), ('Revolutionary Road', 2008), ('Avatar', 2009), ('Avengers: Endgame', 2019), ('Forrest Gump', 1994),
  ('Saving Private Ryan', 1998), ('Top Gun: Maverick', 2022), ('Inside Out 2', 2024), ('The Imaginarium of Doctor Parnassus', 2009),
  ('Old Yeller', 1957), ('Marley & Me', 2008), ('Amélie', 2001), ('Hot Fuzz', 2007), ('O Brother, Where Art Thou?', 2000),
  ('The Artist', 2011), ('Roma', 2018), ('The Lighthouse', 2019), ('Parasite', 2019), ('Oppenheimer', 2023),
  ('War and Peace', 1966), ('The Godfather Part II', 1974), ('The Lord of the Rings: The Return of the King', 2003),
  ('My Best Friend''s Birthday', 1987), ('Reservoir Dogs', 1992), ('Out of Africa', 1985), ('The Shootist', 1976),
  ('The Mummy Returns', 2001), ('North', 1994), ('The Intouchables', 2011), ('A Separation', 2011), ('CODA', 2021),
  ('Borsalino', 1970), ('The Lion King', 1994), ('Aladdin', 1992), ('Amadeus', 1984), ('Terms of Endearment', 1983),
  ('The Dark Knight', 2008), ('Interstellar', 2014), ('Blade Runner 2049', 2017), ('Ben-Hur', 1959), ('Terminator 2: Judgment Day', 1991),
  ('Paycheck', 2003), ('The Dark Tower', 2017), ('Shutter Island', 2010), ('The Night of the Hunter', 1955),
  ('The Godfather', 1972), ('Fantomas', 1964), ('The Big Restaurant', 1966), ('Les Grandes Vacances', 1967),
  ('The Mad Adventures of ''Rabbi'' Jacob', 1973), ('The Great Spree', 1966), ('Don''t Look Now... We''re Being Shot At!', 1966))
ORDER BY MOVIE_TITLE, IMDB_VOTES DESC;

-- 3. Persons by name (the most voted homonym first).
SELECT ID_PERSON, PERSON_NAME, KNOWN_FOR_DEPARTMENT, BIRTH_YEAR, DEATH_YEAR, POPULARITY FROM T_WC_T2S_PERSON
WHERE PERSON_NAME IN ('Christian Bale', 'Michael Keaton', 'Robert Pattinson', 'Sean Connery', 'Roger Moore', 'Clint Eastwood',
  'Woody Allen', 'Marlee Matlin', 'Alan Rickman', 'Carrie Fisher', 'Tatum O''Neal', 'Anna Paquin', 'Glenn Close', 'Amy Adams',
  'Tom Hanks', 'Francis Ford Coppola', 'Michael Haneke', 'Richard Harris', 'Ciarán Hinds', 'David Bradley', 'John Hurt',
  'Charles Laughton', 'Heath Ledger', 'Joaquin Phoenix', 'Mario Puzo', 'Christopher Nolan', 'Denis Villeneuve',
  'Michelle MacLaren', 'Vince Gilligan', 'Olivier de Funès', 'Patrick de Funès', 'Louis de Funès')
  AND COALESCE(DELETED, 0) = 0
ORDER BY PERSON_NAME, POPULARITY DESC;

-- 4. Series by name.
SELECT ID_SERIE, SERIE_TITLE, ORIGINAL_LANGUAGE, NUMBER_OF_SEASONS, SERIE_TYPE FROM T_WC_T2S_SERIE
WHERE SERIE_TITLE IN ('Lupin', 'Marianne', 'Arcane', 'House Hunters', 'The Simpsons', 'Gunsmoke', 'Breaking Bad', 'Friends', 'Doctor Who')
ORDER BY SERIE_TITLE, NUMBER_OF_SEASONS DESC;

-- 5. Computed truths.
-- 12: the highest worldwide revenue; 43: the biggest budget; 14: the biggest loss (budget minus revenue, both known).
SELECT 'revenue' AS KIND, ID_MOVIE, MOVIE_TITLE, RELEASE_YEAR, BUDGET, REVENUE FROM T_WC_T2S_MOVIE ORDER BY REVENUE DESC LIMIT 5;
SELECT 'budget' AS KIND, ID_MOVIE, MOVIE_TITLE, RELEASE_YEAR, BUDGET, REVENUE FROM T_WC_T2S_MOVIE ORDER BY BUDGET DESC LIMIT 8;
SELECT 'loss' AS KIND, ID_MOVIE, MOVIE_TITLE, RELEASE_YEAR, BUDGET, REVENUE, BUDGET - REVENUE AS LOSS FROM T_WC_T2S_MOVIE
WHERE BUDGET > 0 AND REVENUE > 0 ORDER BY BUDGET - REVENUE DESC LIMIT 8;
-- 25: the directors of the most Breaking Bad episodes.
SELECT p.ID_PERSON, p.PERSON_NAME, COUNT(DISTINCT pe.ID_EPISODE) AS EPISODES
FROM T_WC_T2S_PERSON_EPISODE pe JOIN T_WC_T2S_PERSON p ON p.ID_PERSON = pe.ID_PERSON
JOIN T_WC_T2S_EPISODE e ON e.ID_EPISODE = pe.ID_EPISODE
JOIN T_WC_T2S_SERIE s ON s.ID_SERIE = e.ID_SERIE
WHERE s.SERIE_TITLE = 'Breaking Bad' AND pe.CREDIT_TYPE = 'crew' AND pe.CREW_JOB = 'Director'
GROUP BY p.ID_PERSON, p.PERSON_NAME ORDER BY EPISODES DESC LIMIT 5;
