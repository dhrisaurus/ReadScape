-- ReadScape Migration 004: Expanded Catalogue (77 total books with sub-genres/tropes & secondary genres)
-- Safe to re-run (idempotent upserts).

-- Ensure all canonical sub-genre & trope tags exist
insert into public.tags (name, created_by)
select t.name, null
from (values
  ('Romantasy'),
  ('Enemies to Lovers'),
  ('Arranged Marriage'),
  ('Slow Burn'),
  ('Second Chance'),
  ('Contemporary Romance'),
  ('Historical Romance'),
  ('High Fantasy'),
  ('Cozy Fantasy'),
  ('Dark Fantasy'),
  ('Dark Academia'),
  ('Mythology'),
  ('Quest'),
  ('Adventure'),
  ('Whodunit'),
  ('Psychological Thriller'),
  ('Cozy Mystery'),
  ('Space Opera'),
  ('Cyberpunk'),
  ('Dystopian'),
  ('World War II'),
  ('Magical Realism'),
  ('Gothic'),
  ('Classic'),
  ('Ancient History'),
  ('Memoir'),
  ('Behavioral Economics'),
  ('Startup Strategy'),
  ('Neuroscience'),
  ('AI & Computing'),
  ('Astrophysics'),
  ('Stoicism'),
  ('Habit & Mindset'),
  ('Productivity'),
  ('Nature'),
  ('Fantasy'),
  ('Fiction'),
  ('History'),
  ('Biography'),
  ('Business'),
  ('Leadership'),
  ('Psychology'),
  ('Technology'),
  ('Science'),
  ('Philosophy'),
  ('Mystery')
) as t(name)
where not exists (
  select 1 from public.tags existing
  where existing.created_by is null and lower(existing.name) = lower(t.name)
);

-- Update secondary genres on original seed books
update public.catalogue_books set secondary_genre_id = 'literary-fiction' where id = 'piranesi';
update public.catalogue_books set secondary_genre_id = 'historical-fiction' where id in ('circe', 'gentleman-in-moscow');
update public.catalogue_books set secondary_genre_id = 'literary-fiction' where id = 'pride-and-prejudice';
update public.catalogue_books set secondary_genre_id = 'historical-fiction' where id = 'song-of-achilles';
update public.catalogue_books set secondary_genre_id = 'philosophy' where id in ('left-hand-of-darkness', 'cosmos');
update public.catalogue_books set secondary_genre_id = 'science' where id in ('project-hail-mary', 'overstory', 'sapiens');
update public.catalogue_books set secondary_genre_id = 'psychology' where id in ('gone-girl', 'leaders-eat-last');
update public.catalogue_books set secondary_genre_id = 'literary-fiction' where id = 'pachinko';
update public.catalogue_books set secondary_genre_id = 'science' where id = 'braiding-sweetgrass';
update public.catalogue_books set secondary_genre_id = 'technology' where id in ('steve-jobs', 'lean-startup', 'deep-work');
update public.catalogue_books set secondary_genre_id = 'leadership' where id = 'good-to-great';
update public.catalogue_books set secondary_genre_id = 'business' where id = 'thinking-fast-and-slow';
update public.catalogue_books set secondary_genre_id = 'philosophy' where id = 'mans-search-for-meaning';
update public.catalogue_books set secondary_genre_id = 'history' where id in ('innovators', 'meditations');
update public.catalogue_books set secondary_genre_id = 'psychology' where id = 'atomic-habits';

-- Insert expanded catalogue books (Romantasy, tropes, deeper sub-genres)
insert into public.catalogue_books (id, title, author, isbn, publication_year, genre_id, secondary_genre_id, description, cover_url, published) values
  ('fourth-wing', 'Fourth Wing', 'Rebecca Yarros', '978-1-64-937404-2', 2023, 'fantasy', 'romance', 'At Basgiath War College, dragon rider cadets forge deadly bonds while sparks fly between sworn rivals.', 'https://covers.openlibrary.org/b/id/14407898-L.jpg', true),
  ('acotar', 'A Court of Thorns and Roses', 'Sarah J. Maas', '978-1-61-963444-2', 2015, 'fantasy', 'romance', 'A huntress is dragged into a treacherous magical realm where an ancient curse binds fae courts.', 'https://covers.openlibrary.org/b/id/15254465-L.jpg', true),
  ('radiance', 'Radiance', 'Grace Draven', '978-1-94-136707-0', 2015, 'fantasy', 'romance', 'Two strangers from rival kingdoms enter a political marriage and build an unexpected, tender alliance.', 'https://covers.openlibrary.org/b/id/8466651-L.jpg', true),
  ('cruel-prince', 'The Cruel Prince', 'Holly Black', '978-0-31-631027-7', 2018, 'fantasy', 'romance', 'Mortal Jude fights for power in the High Court of Faerie while locking wits with wicked Prince Cardan.', 'https://covers.openlibrary.org/b/id/8361789-L.jpg', true),
  ('divine-rivals', 'Divine Rivals', 'Rebecca Ross', '978-1-25-085743-9', 2023, 'fantasy', 'romance', 'Two rival journalists correspond unknowingly through enchanted typewriters amidst a war of gods.', 'https://covers.openlibrary.org/b/id/13268161-L.jpg', true),
  ('fate-inked-in-blood', 'A Fate Inked in Blood', 'Danielle L. Jensen', '978-0-59-359985-3', 2024, 'fantasy', 'romance', 'A Norse shield-maiden bound by an unwanted marriage discovers divine magic and forbidden attraction.', 'https://covers.openlibrary.org/b/id/14599789-L.jpg', true),
  ('legends-and-lattes', 'Legends & Lattes', 'Travis Baldree', '978-1-25-088608-8', 2022, 'fantasy', 'romance', 'An orc barbarian retires from adventure to open the first coffee shop in a bustling fantasy city.', 'https://covers.openlibrary.org/b/id/13028635-L.jpg', true),
  ('poppy-war', 'The Poppy War', 'R. F. Kuang', '978-0-06-266256-9', 2018, 'fantasy', null, 'A war orphan earns a place at a prestigious military academy and awakens dangerous shamanic power.', 'https://covers.openlibrary.org/b/id/8463552-L.jpg', true),
  ('hating-game', 'The Hating Game', 'Sally Thorne', '978-0-06-243959-8', 2016, 'romance', null, 'Two fiercely competitive executive assistants wage an escalating office prank war for a single promotion.', 'https://covers.openlibrary.org/b/id/9247684-L.jpg', true),
  ('book-lovers', 'Book Lovers', 'Emily Henry', '978-0-59-333483-6', 2022, 'romance', null, 'A cutthroat literary agent keeps running into her brooding editorial nemesis in a small North Carolina town.', 'https://covers.openlibrary.org/b/id/11567819-L.jpg', true),
  ('marriage-portrait', 'The Marriage Portrait', 'Maggie O''Farrell', '978-0-59-332062-4', 2022, 'romance', 'historical-fiction', 'Young Lucrezia de'' Medici enters a perilous Renaissance arranged marriage to the Duke of Ferrara.', 'https://covers.openlibrary.org/b/id/12941223-L.jpg', true),
  ('viscount-who-loved-me', 'The Viscount Who Loved Me', 'Julia Quinn', '978-0-06-314132-2', 2000, 'romance', 'historical-fiction', 'Anthony Bridgerton sets out to marry sensibly—until his bride''s fiercely protective older sister intervenes.', 'https://covers.openlibrary.org/b/id/492893-L.jpg', true),
  ('love-hypothesis', 'The Love Hypothesis', 'Ali Hazelwood', '978-0-59-333682-3', 2021, 'romance', null, 'A PhD candidate enters a fake dating arrangement with a famously grumpy young biology professor.', 'https://covers.openlibrary.org/b/id/10601402-L.jpg', true),
  ('happy-place', 'Happy Place', 'Emily Henry', '978-0-59-344127-5', 2023, 'romance', null, 'Former fiancés pretend to still be together for one last week at their friends'' Maine cottage.', 'https://covers.openlibrary.org/b/id/13233403-L.jpg', true),
  ('nineteen-eighty-four', 'Nineteen Eighty-Four', 'George Orwell', '978-0-45-152493-5', 1949, 'science-fiction', 'philosophy', 'Winston Smith navigates surveillance, doublethink, and forbidden rebellion in Oceania.', 'https://covers.openlibrary.org/b/id/9267242-L.jpg', true),
  ('neuromancer', 'Neuromancer', 'William Gibson', '978-0-44-156959-5', 1984, 'science-fiction', 'technology', 'A washed-up console cowboy is hired for one last cyberspace heist against a powerful AI.', 'https://covers.openlibrary.org/b/id/283860-L.jpg', true),
  ('hyperion', 'Hyperion', 'Dan Simmons', '978-0-55-328368-6', 1989, 'science-fiction', null, 'Seven pilgrims travel to the Time Tombs on Hyperion, each carrying a story that shapes humanity''s fate.', 'https://covers.openlibrary.org/b/id/380332-L.jpg', true),
  ('red-rising', 'Red Rising', 'Pierce Brown', '978-0-34-553978-6', 2014, 'science-fiction', 'fantasy', 'Darrow, a low-caste miner on Mars, infiltrates the ruling Gold elite to ignite a revolution.', 'https://covers.openlibrary.org/b/id/7316188-L.jpg', true),
  ('and-then-there-were-none', 'And Then There Were None', 'Agatha Christie', '978-0-06-207348-8', 1939, 'mystery-thriller', null, 'Ten strangers invited to an isolated island are accused of past crimes—and begin vanishing one by one.', 'https://covers.openlibrary.org/b/id/11172296-L.jpg', true),
  ('silent-patient', 'The Silent Patient', 'Alex Michaelides', '978-1-25-030169-7', 2018, 'mystery-thriller', 'psychology', 'A criminal psychotherapist becomes obsessed with uncovering why a famed painter stopped speaking.', 'https://covers.openlibrary.org/b/id/9407338-L.jpg', true),
  ('secret-history', 'The Secret History', 'Donna Tartt', '978-1-40-003170-2', 1992, 'mystery-thriller', 'literary-fiction', 'An elite group of classics students at a Vermont college cross an irreversible line during an ancient rite.', 'https://covers.openlibrary.org/b/id/744854-L.jpg', true),
  ('thursday-murder-club', 'The Thursday Murder Club', 'Richard Osman', '978-1-98-488096-3', 2020, 'mystery-thriller', null, 'Four sharp-witted retirees meet weekly to solve cold cases until a real murder lands on their doorstep.', 'https://covers.openlibrary.org/b/id/10201431-L.jpg', true),
  ('all-the-light-we-cannot-see', 'All the Light We Cannot See', 'Anthony Doerr', '978-1-47-674658-6', 2014, 'historical-fiction', null, 'A blind French girl and a German boy''s paths converge in occupied Saint-Malo during World War II.', 'https://covers.openlibrary.org/b/id/14559680-L.jpg', true),
  ('nightingale', 'The Nightingale', 'Kristin Hannah', '978-0-31-257722-3', 2015, 'historical-fiction', 'romance', 'Two sisters in occupied France take vastly different, courageous paths to resist and survive.', 'https://covers.openlibrary.org/b/id/8314147-L.jpg', true),
  ('pachinko', 'Pachinko', 'Min Jin Lee', '978-1-45-556392-0', 2017, 'historical-fiction', 'literary-fiction', 'Four generations of a resilient Korean family fight to build a life in twentieth-century Japan.', 'https://covers.openlibrary.org/b/id/8044605-L.jpg', true),
  ('one-hundred-years-of-solitude', 'One Hundred Years of Solitude', 'Gabriel García Márquez', '978-0-06-088328-7', 1967, 'literary-fiction', null, 'The mythic rise and fall of the Buendía family in the isolated town of Macondo.', 'https://covers.openlibrary.org/b/id/12627383-L.jpg', true),
  ('rebecca', 'Rebecca', 'Daphne du Maurier', '978-0-38-073040-7', 1938, 'literary-fiction', 'mystery-thriller', 'A young bride arrives at Manderley estate only to find the house haunted by the shadow of its first mistress.', 'https://covers.openlibrary.org/b/id/8238729-L.jpg', true),
  ('spqr', 'SPQR: A History of Ancient Rome', 'Mary Beard', '978-0-87-140423-7', 2015, 'history', null, 'A vivid portrait of how Rome grew from an insignificant village into an empire spanning three continents.', 'https://covers.openlibrary.org/b/id/7418788-L.jpg', true),
  ('dawn-of-everything', 'The Dawn of Everything', 'David Graeber & David Wengrow', '978-0-37-415735-7', 2021, 'history', 'philosophy', 'A bold rethinking of early human societies, cities, and the origins of freedom and inequality.', 'https://covers.openlibrary.org/b/id/11359192-L.jpg', true),
  ('when-breath-becomes-air', 'When Breath Becomes Air', 'Paul Kalanithi', '978-0-81-298840-6', 2016, 'biography-memoir', 'philosophy', 'A neurosurgeon facing terminal lung cancer reflects on mortality, purpose, and what makes life worth living.', 'https://covers.openlibrary.org/b/id/11463139-L.jpg', true),
  ('zero-to-one', 'Zero to One', 'Peter Thiel & Blake Masters', '978-0-80-413929-8', 2014, 'business', 'technology', 'Notes on startups and how to build companies that create genuinely new value.', 'https://covers.openlibrary.org/b/id/9002334-L.jpg', true),
  ('hard-thing-about-hard-things', 'The Hard Thing About Hard Things', 'Ben Horowitz', '978-0-06-227320-8', 2014, 'business', 'leadership', 'Unvarnished advice on leading companies through crises when there are no easy answers.', 'https://covers.openlibrary.org/b/id/7279515-L.jpg', true),
  ('daring-greatly', 'Daring Greatly', 'Brené Brown', '978-1-59-240841-2', 2012, 'leadership', 'psychology', 'How the courage to be vulnerable transforms leadership, creativity, and connection.', 'https://covers.openlibrary.org/b/id/7367250-L.jpg', true),
  ('start-with-why', 'Start with Why', 'Simon Sinek', '978-1-59-184644-4', 2009, 'leadership', 'business', 'How great leaders inspire action by beginning with purpose before process or product.', 'https://covers.openlibrary.org/b/id/6395237-L.jpg', true),
  ('predictably-irrational', 'Predictably Irrational', 'Dan Ariely', '978-0-06-135324-6', 2008, 'psychology', 'business', 'Experiments revealing the hidden cognitive forces that shape our daily choices and prices.', 'https://covers.openlibrary.org/b/id/2314080-L.jpg', true),
  ('body-keeps-the-score', 'The Body Keeps the Score', 'Bessel van der Kolk', '978-0-14-312774-1', 2014, 'psychology', 'science', 'How trauma reshapes mind and body, and the neurobiological paths toward recovery.', 'https://covers.openlibrary.org/b/id/8315367-L.jpg', true),
  ('alignment-problem', 'The Alignment Problem', 'Brian Christian', '978-0-39-363582-9', 2020, 'technology', 'philosophy', 'How machine learning researchers grapple with making artificial intelligence reflect human values.', 'https://covers.openlibrary.org/b/id/10678431-L.jpg', true),
  ('brief-history-of-time', 'A Brief History of Time', 'Stephen Hawking', '978-0-55-338016-3', 1988, 'science', null, 'Stephen Hawking''s accessible journey through black holes, relativity, and the origin of the universe.', 'https://covers.openlibrary.org/b/id/10432365-L.jpg', true),
  ('the-gene', 'The Gene: An Intimate History', 'Siddhartha Mukherjee', '978-1-47-673350-0', 2016, 'science', 'history', 'The story of heredity from Mendel''s monastery garden to modern gene editing.', 'https://covers.openlibrary.org/b/id/11320163-L.jpg', true),
  ('letters-from-a-stoic', 'Letters from a Stoic', 'Seneca', '978-0-14-044210-6', 65, 'philosophy', null, 'Seneca''s timeless letters on friendship, resilience, simplicity, and mastering one''s own mind.', 'https://covers.openlibrary.org/b/id/103759-L.jpg', true),
  ('mindset', 'Mindset', 'Carol S. Dweck', '978-0-34-547232-8', 2006, 'self-development', 'psychology', 'How adopting a growth mindset reshapes learning, resilience, and creative achievement.', 'https://covers.openlibrary.org/b/id/746414-L.jpg', true),
  ('essentialism', 'Essentialism', 'Greg McKeown', '978-0-80-413738-6', 2014, 'self-development', null, 'The disciplined pursuit of less—focusing energy only on what truly matters.', 'https://covers.openlibrary.org/b/id/7285986-L.jpg', true)
on conflict (id) do update
  set title = excluded.title,
      author = excluded.author,
      isbn = excluded.isbn,
      publication_year = excluded.publication_year,
      genre_id = excluded.genre_id,
      secondary_genre_id = excluded.secondary_genre_id,
      description = excluded.description,
      cover_url = excluded.cover_url,
      published = excluded.published;

with pairs(book_id, tag_name) as (
  values
    ('fourth-wing', 'Romantasy'), ('fourth-wing', 'Enemies to Lovers'), ('fourth-wing', 'High Fantasy'), ('fourth-wing', 'Fantasy'),
    ('acotar', 'Romantasy'), ('acotar', 'Enemies to Lovers'), ('acotar', 'High Fantasy'), ('acotar', 'Fantasy'),
    ('radiance', 'Romantasy'), ('radiance', 'Arranged Marriage'), ('radiance', 'Slow Burn'), ('radiance', 'Fantasy'),
    ('cruel-prince', 'Romantasy'), ('cruel-prince', 'Enemies to Lovers'), ('cruel-prince', 'Dark Fantasy'), ('cruel-prince', 'Fantasy'),
    ('divine-rivals', 'Romantasy'), ('divine-rivals', 'Enemies to Lovers'), ('divine-rivals', 'Slow Burn'), ('divine-rivals', 'Fantasy'),
    ('fate-inked-in-blood', 'Romantasy'), ('fate-inked-in-blood', 'Mythology'), ('fate-inked-in-blood', 'Arranged Marriage'), ('fate-inked-in-blood', 'Fantasy'),
    ('legends-and-lattes', 'Cozy Fantasy'), ('legends-and-lattes', 'Slow Burn'), ('legends-and-lattes', 'Fantasy'), ('legends-and-lattes', 'Fiction'),
    ('poppy-war', 'Dark Fantasy'), ('poppy-war', 'High Fantasy'), ('poppy-war', 'Fantasy'),
    ('hating-game', 'Enemies to Lovers'), ('hating-game', 'Contemporary Romance'),
    ('book-lovers', 'Enemies to Lovers'), ('book-lovers', 'Contemporary Romance'), ('book-lovers', 'Slow Burn'),
    ('marriage-portrait', 'Arranged Marriage'), ('marriage-portrait', 'Historical Romance'), ('marriage-portrait', 'Fiction'),
    ('viscount-who-loved-me', 'Enemies to Lovers'), ('viscount-who-loved-me', 'Historical Romance'), ('viscount-who-loved-me', 'Arranged Marriage'),
    ('love-hypothesis', 'Slow Burn'), ('love-hypothesis', 'Contemporary Romance'), ('love-hypothesis', 'Dark Academia'),
    ('happy-place', 'Second Chance'), ('happy-place', 'Contemporary Romance'),
    ('nineteen-eighty-four', 'Dystopian'), ('nineteen-eighty-four', 'Classic'), ('nineteen-eighty-four', 'Philosophy'),
    ('neuromancer', 'Cyberpunk'), ('neuromancer', 'Technology'), ('neuromancer', 'Classic'),
    ('hyperion', 'Space Opera'), ('hyperion', 'Adventure'), ('hyperion', 'Classic'),
    ('red-rising', 'Dystopian'), ('red-rising', 'Adventure'), ('red-rising', 'Space Opera'),
    ('and-then-there-were-none', 'Whodunit'), ('and-then-there-were-none', 'Classic'), ('and-then-there-were-none', 'Fiction'),
    ('silent-patient', 'Psychological Thriller'), ('silent-patient', 'Psychology'),
    ('secret-history', 'Dark Academia'), ('secret-history', 'Psychological Thriller'), ('secret-history', 'Fiction'),
    ('thursday-murder-club', 'Cozy Mystery'), ('thursday-murder-club', 'Whodunit'), ('thursday-murder-club', 'Fiction'),
    ('all-the-light-we-cannot-see', 'World War II'), ('all-the-light-we-cannot-see', 'History'), ('all-the-light-we-cannot-see', 'Fiction'),
    ('nightingale', 'World War II'), ('nightingale', 'Historical Romance'), ('nightingale', 'History'),
    ('pachinko', 'History'), ('pachinko', 'Classic'), ('pachinko', 'Fiction'),
    ('one-hundred-years-of-solitude', 'Magical Realism'), ('one-hundred-years-of-solitude', 'Classic'), ('one-hundred-years-of-solitude', 'Fiction'),
    ('rebecca', 'Gothic'), ('rebecca', 'Classic'), ('rebecca', 'Psychological Thriller'),
    ('spqr', 'Ancient History'), ('spqr', 'History'),
    ('dawn-of-everything', 'Ancient History'), ('dawn-of-everything', 'History'), ('dawn-of-everything', 'Philosophy'),
    ('when-breath-becomes-air', 'Memoir'), ('when-breath-becomes-air', 'Biography'), ('when-breath-becomes-air', 'Philosophy'), ('when-breath-becomes-air', 'Psychology'),
    ('zero-to-one', 'Startup Strategy'), ('zero-to-one', 'Business'), ('zero-to-one', 'Technology'),
    ('hard-thing-about-hard-things', 'Startup Strategy'), ('hard-thing-about-hard-things', 'Business'), ('hard-thing-about-hard-things', 'Leadership'),
    ('daring-greatly', 'Leadership'), ('daring-greatly', 'Psychology'), ('daring-greatly', 'Habit & Mindset'),
    ('start-with-why', 'Leadership'), ('start-with-why', 'Business'),
    ('predictably-irrational', 'Behavioral Economics'), ('predictably-irrational', 'Psychology'), ('predictably-irrational', 'Business'),
    ('body-keeps-the-score', 'Neuroscience'), ('body-keeps-the-score', 'Psychology'), ('body-keeps-the-score', 'Science'),
    ('alignment-problem', 'AI & Computing'), ('alignment-problem', 'Technology'), ('alignment-problem', 'Philosophy'),
    ('brief-history-of-time', 'Astrophysics'), ('brief-history-of-time', 'Science'), ('brief-history-of-time', 'Classic'),
    ('the-gene', 'Science'), ('the-gene', 'History'),
    ('letters-from-a-stoic', 'Stoicism'), ('letters-from-a-stoic', 'Philosophy'), ('letters-from-a-stoic', 'Classic'),
    ('mindset', 'Habit & Mindset'), ('mindset', 'Psychology'),
    ('essentialism', 'Productivity'), ('essentialism', 'Habit & Mindset'),
    ('pride-and-prejudice', 'Enemies to Lovers'), ('pride-and-prejudice', 'Historical Romance'), ('pride-and-prejudice', 'Slow Burn'),
    ('song-of-achilles', 'Historical Romance'),
    ('dune', 'Space Opera'),
    ('project-hail-mary', 'Space Opera'),
    ('braiding-sweetgrass', 'Memoir'),
    ('educated', 'Memoir'),
    ('thinking-fast-and-slow', 'Behavioral Economics'),
    ('mans-search-for-meaning', 'Memoir'),
    ('innovators', 'AI & Computing'),
    ('cosmos', 'Astrophysics'),
    ('meditations', 'Stoicism'),
    ('atomic-habits', 'Habit & Mindset'), ('atomic-habits', 'Productivity'),
    ('deep-work', 'Productivity'), ('deep-work', 'Habit & Mindset')
)
insert into public.catalogue_book_tags (book_id, tag_id)
select p.book_id, t.id
from pairs p
join public.tags t on t.created_by is null and lower(t.name) = lower(p.tag_name)
on conflict do nothing;
