-- ============================================================================
-- French questions damaged by the automatic translation (QUESTION_FR)
-- ============================================================================
-- Whole bank proofread on 2026-12-26. 121 rows: words left in English or Russian,
-- grammar errors, titles the translator invented, and French questions it answered or
-- replaced instead of keeping. Deliberate typos ("Le Parain", "Sherlok") are untouched,
-- and so is QUESTION.
-- Writes T_WC_T2S_EVALUATION only. Guard: a row changes only while QUESTION_FR is, byte
-- for byte, the text proofread; a re-run changes nothing. OLD_FR keeps every former text.
-- ============================================================================
SET NAMES utf8mb4 COLLATE utf8mb4_unicode_ci;

CREATE TEMPORARY TABLE TMP_FIX_FR (
  ID INT PRIMARY KEY, OLD_FR TEXT NOT NULL, NEW_FR TEXT NOT NULL
) DEFAULT CHARSET = utf8mb4 COLLATE = utf8mb4_unicode_ci;

INSERT INTO TMP_FIX_FR (ID, OLD_FR, NEW_FR) VALUES
(57, 'Quels sont les affiches polonaises du film The Big Lebowski ?', 'Quelles sont les affiches polonaises du film The Big Lebowski ?'),
(63, 'Quels films de la Collection Criterion ont été sortis en 1967 ?', 'Quels films de la Collection Criterion sont sortis en 1967 ?'),
(83, 'Quels sont les affiches japonaises du film Taxi Driver ?', 'Quelles sont les affiches japonaises du film Taxi Driver ?'),
(84, 'Film La condition', 'Film The Condition'),
(85, 'Quelles sont les films ayant généré le plus de revenus cette année et quels sont les revenus pour chaque film ?', 'Quels sont les films ayant généré le plus de revenus cette année et quels sont les revenus pour chaque film ?'),
(102, 'Adaptation cinématographique', 'Film Adaptation'),
(104, 'Film intitulé L''Adaptation', 'Film intitulé The Adaptation'),
(126, 'Quels sont les thèmes principaux explorés dans les films de la nouvelle vague française ?', 'Les films de la nouvelle vague française'),
(140, 'Film dont le titre est « Où ou Quand » sorti en 2003', 'Film dont le titre est « Where or When » sorti en 2003'),
(142, 'Évaluez-vous l''impact émotionnel du film "Le Feu follet" sur le public ?', 'Film le feu follet'),
(143, 'Évaluez-vous l''intrigue du film "Le Feu follet" ?', 'Film le feu-follet'),
(146, 'Évaluer Festen', 'Film Festen'),
(152, 'Afficher les séries avec SERIE_TITLE = "The Office" diffusées après 2004.', 'Afficher les séries avec SERIE_TITLE = "The Office" diffusées pour la première fois après 2004.'),
(173, 'Quels films adaptés d''un roman de Stephen King (crédit d''écriture) ont été sortis après 2000 ?', 'Quels films adaptés d''un roman de Stephen King (crédit d''écriture) sont sortis après 2000 ?'),
(174, 'Quels films adaptés d''un roman de Stephen King ont été sortis après 2000 ?', 'Quels films adaptés d''un roman de Stephen King sont sortis après 2000 ?'),
(176, 'Quels films de la collection Criterion ont été sortis dans les années 1950 ?', 'Quels films de la collection Criterion sont sortis dans les années 1950 ?'),
(180, 'Quelle série scénarisée a été diffusée pour la première fois entre 2010 et 2015 sur AMC ?', 'Quelles séries scénarisées ont été diffusées pour la première fois entre 2010 et 2015 sur AMC ?'),
(181, 'Listez les mini-séries en français (LANGUE_ORIGINALE=''fr'') diffusées pour la première fois après 2018.', 'Listez les mini-séries en français (ORIGINAL_LANGUAGE=''fr'') diffusées pour la première fois après 2018.'),
(183, 'Quelle série crédite Shonda Rhimes en tant que créatrice ?', 'Quelles séries créditent Shonda Rhimes en tant que créatrice ?'),
(198, 'Quelle série originale Netflix a été diffusée pour la première fois en 2023 ?', 'Quelles séries originales Netflix ont été diffusées pour la première fois en 2023 ?'),
(210, 'Quels films westerns ont joué John Wayne ?', 'Dans quels westerns John Wayne a-t-il joué ?'),
(212, 'Quelle série télévisée a été diffusée et terminée la même année ?', 'Quelles séries télévisées ont commencé et se sont terminées la même année ?'),
(230, 'Questions d''évaluation', 'Drame western'),
(297, 'Évaluez-vous l''authenticité de la représentation de la résistance italienne dans le film "Roma città aperta" ?', 'Film Roma città aperta'),
(298, 'Évaluez-vous les effets spéciaux du film "La guerre des étoiles" ?', 'Film La guerre des étoiles'),
(299, 'Évaluez-vous l''impact visuel du film sur votre expérience globale ?', 'Film Le fabuleux destin d''Amélie poulain'),
(320, 'Évaluez-vous l''intrigue du film "Le Comte de Monte Cristo" ?', 'Films Le comte de Monte Cristo'),
(364, 'Qui a réalisé la cinématographie du film Le mépris ?', 'Qui a signé la photographie du film Le Mépris ?'),
(368, 'Filmez-vous un témoin ?', 'Film un témoin'),
(369, 'Quel est votre avis sur le film western réalisé par Robert Wise avec Robert Mitchum ?', 'Film western réalisé par Robert Wise avec Robert Mitchum'),
(386, 'Le dernier film d''horreur', 'Film intitulé The Last Horror Movie'),
(392, 'Le film "Le Grand Sommeil" a-t-il bien capturé l''essence du roman original de Raymond Chandler ?', 'Le film le grand sommeil tourné dans les années 40'),
(405, 'Film de 1993 Le changement', 'Film The Changeling de 1993'),
(406, 'Film de 2010 Entre tes mains', 'Film In Your Hands de 2010'),
(411, 'Directeurs japonais', 'Réalisateurs japonais'),
(429, 'Film continental ''25', 'Film Kontinental ''25'),
(436, 'Répertorier les films dont la langue principale est l''anglais OÙ TYPE_DE_FILM = ''70 mm''', 'Répertorier les films dont la langue principale est l''anglais WHERE FILM_TYPE = ''70 mm'''),
(456, 'Des films avec Humphrey Bogart et Lauren Bacall incluent "Le Port de l''angoisse" (To Have and Have Not), "Le Grand Sommeil" (The Big Sleep), "Les Passagers de la nuit" (Dark Passage), et "Key Largo".', 'Films avec Bogart humphrey et Lauren Bacal'),
(481, 'Les films de Martin Scorsese avec Leonardo DiCaprio sont : "Gangs of New York", "Aviator", "Les Infiltrés", "Shutter Island", "Le Loup de Wall Street" et "Killers of the Flower Moon".', 'Films de Martin Scorsese avec Leonard di caprio'),
(490, 'Film réalisés par martin scorcese avec leonardo di caprio', 'Films réalisés par martin scorcese avec leonardo di caprio'),
(516, 'Évaluez-vous l''intrigue du film "La chevauchée fantastique" ?', 'Film La chevauchée fantastique'),
(518, 'Évaluez-vous l''intrigue du film "Le ciel est à vous" ?', 'Film le ciel est à vous'),
(520, 'Évaluez-vous les objectifs du projet ?', 'Série la mesas'),
(539, 'Film réalisés par martin scorcese avec joe pesci', 'Films réalisés par martin scorcese avec joe pesci'),
(572, 'Quelles sont les forces et les faiblesses de ce projet ?', 'Quels sont les 100 réalisateurs japonais les plus populaires ?'),
(584, 'Film Une soirée intime avec Adam Pally', 'Film An Intimate Evening with Adam Pally'),
(586, 'Ailes de film', 'Film Wings'),
(589, 'Évaluez-vous le développement des personnages dans le film "La Dame de Shanghaï" ?', 'Film La Dame de Shanghaï'),
(597, 'Film évaluez tous les risques', 'Film classe tout risque'),
(599, 'Film dérangé', 'Film Deranged'),
(607, 'Évaluez-vous l''authenticité de la représentation de la vie bohème dans le film ?', 'Film la vie de bohème'),
(617, 'Film Bon garçon', 'Film Good Boy'),
(619, 'Fils d''un étranger', 'Film Son of a Stranger'),
(620, 'Le film La Maison du Bonheur', 'Film The House of Mirth'),
(625, 'Évaluez-vous la qualité de la cinématographie dans le film "La Plage" ?', 'Film la plage'),
(633, 'Personne Neuf Antico', 'Personne Nine Antico'),
(645, 'Film La Vengeance des Braves', 'Film The Bravest Revenge'),
(646, 'Film plus sexy des contes de Canterbury', 'Film More Sexy Canterbury Tales'),
(647, 'Film la touche finale', 'Film The Finishing Touch'),
(650, 'Film l''organisateur', 'Film The Organizer'),
(651, 'Film DANS LA COUPE', 'Film In the Cut'),
(655, 'Documentaire William S. Burroughs : Un homme à l''intérieur', 'Documentaire William S. Burroughs : A Man Within'),
(656, 'Documentaire sur William S. Burroughs : Un homme à l''intérieur', 'Documentaire sur William S. Burroughs : A Man Within'),
(658, 'Le film Le Temps de leur vie', 'Film The Time of Their Lives'),
(660, 'Film Faisons l''amour', 'Film Let''s Make Love'),
(661, 'Son et fureur du film', 'Film Sound and Fury'),
(662, 'Film Pacifique Sud', 'Film South Pacific'),
(696, 'Film Le Grand O''Malley', 'Film The Great O''Malley'),
(712, 'Bandit du temps de film', 'Film time bandit'),
(831, 'Personne Dany Elfman', 'Personne Danny Elfman'),
(835, 'Film au-delà de la vallée des poupées', 'Film Beyond the Valley of the Dolls'),
(851, 'Film Tron Arès', 'Film Tron Ares'),
(884, 'What are the movies in color with Humphrey Bogart?', 'Quels sont les films en couleurs avec Humphrey Bogart ?'),
(892, 'Quels sont les meilleurs court métrages en français?', 'Quels sont les meilleurs courts métrages en français ?'),
(914, 'Film malgré la neige qui tombe', 'Film Despite the Falling Snow'),
(916, 'Le film "Les rêves secrets de Mona Q"', 'Film The Secret Dreams of Mona Q'),
(923, 'Film Jubilé', 'Film Jubilee'),
(946, 'Répertorier les contenus (films et séries) réalisé ou créé par Alfred Hitchcock.', 'Répertorier les contenus (films et séries) réalisés ou créés par Alfred Hitchcock.'),
(953, 'Quelle est la valeur sentimentale de ce film pour vous ?', 'Film valeur sentimentale'),
(987, 'Relais', 'Relay'),
(1033, 'film Vingt-quatre heures pour tuer', 'film Twenty-Four Hours to Kill'),
(1051, 'Film La Veuve Insatiable', 'film The Insatiable Widow'),
(1056, 'Film Marty Suprême', 'Film Marty Supreme'),
(1082, 'Film trois petites bières', 'Film Three Little Beers'),
(1083, 'Témoignage documentaire en tant qu''image', 'Documentaire Testimony as an image'),
(1086, 'Film intitulé « National Theater Docteur Folamour »', 'Film intitulé « National Theater Doctor Strangelove »'),
(1087, 'Film avec le titre Théâtre national Docteur Folamour', 'Film avec le titre National Theater Doctor Strangelove'),
(1101, 'Film intitulé après la chasse', 'Film intitulé After the Hunt'),
(1115, 'Film intitulé Théâtre national Docteur Folamour', 'Film intitulé National Theater Doctor Strangelove'),
(2168, 'Films longs métrages Technicolor sortis dans les années 50', 'Longs métrages en Technicolor sortis dans les années 50'),
(2179, 'Movie کلوزآپ ، نمای نزدیک', 'Film کلوزآپ ، نمای نزدیک'),
(2200, 'Dans quelle trilogie le film « Le Bon, la Brute et le Truand » fait-il partie ?', 'De quelle trilogie le film « Le Bon, la Brute et le Truand » fait-il partie ?'),
(2310, 'Quelles personnes ont remporté la 1ère cérémonie des Oscars ?', 'Quelles personnes ont été récompensées lors de la 1re cérémonie des Oscars ?'),
(2311, 'Quels films ont remporté la 1ère cérémonie des Oscars ?', 'Quels films ont été récompensés lors de la 1re cérémonie des Oscars ?'),
(2313, 'Combien de prix Oscar Katharine Hepburn a-t-elle remportés ?', 'Combien d''Oscars Katharine Hepburn a-t-elle remportés ?'),
(2326, 'Montre-moi 5 bandes d''annonces de film prises au hasard', 'Montre-moi 5 bandes-annonces de films prises au hasard'),
(2349, 'Combien de prix Oscar Walt Disney a-t-il remportés ?', 'Combien d''Oscars Walt Disney a-t-il remportés ?'),
(2386, 'Séries SF et fantastique diffusées après 2015', 'Séries SF et fantastique diffusées pour la première fois après 2015'),
(2471, 'Liste des mini-séries Populaires en ce moment', 'Liste des mini-séries populaires en ce moment'),
(2489, 'Liste les films réalisés par Clint Eastwood dans lesquels il interprète égalent un rôle', 'Liste les films réalisés par Clint Eastwood dans lesquels il interprète également un rôle'),
(2497, 'Un homme prête son appartement à ses patrons pour leurs affaires et tombe amoureux de l''opératrice d''ascenseur.', 'Un homme prête son appartement à ses patrons pour leurs liaisons et tombe amoureux de la liftière.'),
(2500, 'Films et series de la Collection Criterion', 'Films et séries de la Collection Criterion'),
(2511, 'Quels réalisateurs ont tourné avec Tom Hanks plus de trois fois ? (on attend des person, pas des movie)', 'Quels réalisateurs ont tourné avec Tom Hanks plus de trois fois ? (on attend des personnes, pas des films)'),
(2514, 'Liste les séries télévisées qui débuteront dans The Next 30 Days', 'Liste les séries télévisées qui débuteront dans les 30 prochains jours'),
(2515, 'Liste les collections de films Анимация', 'Liste les collections de films d''animation'),
(2516, 'Films Longer que Three Hours Rated Выше 8', 'Films de plus de trois heures notés au-dessus de 8'),
(2520, 'Séries télévisées très Rated qui se sont terminées après une seule saison', 'Séries télévisées très bien notées qui se sont terminées après une seule saison'),
(2521, 'Liste les collections de films Анимация', 'Liste les collections de films d''animation'),
(2522, 'Quels Other films sont sortis la même année que Pulp Fiction ?', 'Quels autres films sont sortis la même année que Pulp Fiction ?'),
(2523, 'Les films de la Criterion Collection avec les numéros de Spine les plus élevés', 'Les films de la Criterion Collection avec les numéros de spine les plus élevés'),
(2526, 'Quels films हयाओ मियाजाकी a-t-il réalisés ?', 'Quels films हयाओ मियाज़ाकी a-t-il réalisés ?'),
(2549, 'Quelle est la duree cumulee de tous les films de Christopher Nolan ?', 'Quelle est la durée cumulée de tous les films de Christopher Nolan ?'),
(2551, 'Combien y a-t-il de series televisees ?', 'Combien y a-t-il de séries télévisées ?'),
(2554, 'Combien de temps faudrait-il pour regarder tous les films Harry Potter a la suite ?', 'Combien de temps faudrait-il pour regarder tous les films Harry Potter à la suite ?'),
(2557, 'Liste les films Harry Potter avec seulement leur duree, du plus long au plus court.', 'Liste les films Harry Potter avec seulement leur durée, du plus long au plus court.'),
(2942, 'Quelle part des films de Hitchcock est en noir et blanc ? représente par un camembert', 'Quelle part des films de Hitchcock est en noir et blanc ? Représente-la par un camembert'),
(2943, 'Quelle part des Palmes d''or a été remportée par des films français ? représente par un camembert', 'Quelle part des Palmes d''or a été remportée par des films français ? Représente-la par un camembert'),
(3068, 'Films avec Cleopatre comme personnage', 'Films avec Cléopâtre comme personnage'),
(3105, 'Y a-t-il des réalisateurs qui n''ont fait qu''un seul film, et qu''il était vraiment bon ?', 'Y a-t-il des réalisateurs qui n''ont fait qu''un seul film, et qui était vraiment bon ?'),
(3121, 'Michael Powell and Emeric Pressburger : tous leurs films', 'Michael Powell et Emeric Pressburger : tous leurs films');

SELECT '1. Rows whose text is no longer the one proofread (left alone)' AS SECTION;
SELECT F.ID, E.DELETED, E.QUESTION_FR, F.OLD_FR
FROM TMP_FIX_FR F LEFT JOIN T_WC_T2S_EVALUATION E ON E.ID_T2S_EVALUATION = F.ID
WHERE E.ID_T2S_EVALUATION IS NULL OR BINARY E.QUESTION_FR <> BINARY F.OLD_FR OR E.QUESTION_FR IS NULL;

UPDATE T_WC_T2S_EVALUATION E JOIN TMP_FIX_FR F ON F.ID = E.ID_T2S_EVALUATION
SET E.QUESTION_FR = F.NEW_FR, E.TIM_UPDATED = NOW()
WHERE BINARY E.QUESTION_FR = BINARY F.OLD_FR;
SELECT '2. Rows updated' AS SECTION, ROW_COUNT() AS N;

-- 2249: the last digit of the year was cut ("année de sortie, 196").
UPDATE T_WC_T2S_EVALUATION
SET QUESTION_FR = CONCAT(QUESTION_FR, '8'), TIM_UPDATED = NOW()
WHERE ID_T2S_EVALUATION = 2249 AND RIGHT(QUESTION_FR, 5) = ', 196';
SELECT '3. Row 2249 completed' AS SECTION, ROW_COUNT() AS N;

SELECT '4. After' AS SECTION;
SELECT E.ID_T2S_EVALUATION AS ID, E.IS_SAMPLE AS S, E.IS_SHOWCASE AS W, E.IS_EVAL AS E, E.QUESTION, E.QUESTION_FR
FROM T_WC_T2S_EVALUATION E
WHERE E.ID_T2S_EVALUATION = 2249 OR E.ID_T2S_EVALUATION IN (SELECT ID FROM TMP_FIX_FR)
ORDER BY E.ID_T2S_EVALUATION;

SELECT '5. Live questions still holding Cyrillic in French only' AS SECTION;
SELECT ID_T2S_EVALUATION, QUESTION, QUESTION_FR FROM T_WC_T2S_EVALUATION
WHERE COALESCE(DELETED, 0) = 0 AND QUESTION_FR REGEXP '[а-яА-Я]' AND QUESTION NOT REGEXP '[а-яА-Я]';
