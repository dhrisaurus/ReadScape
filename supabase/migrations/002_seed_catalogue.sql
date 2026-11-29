-- ReadScape Master Catalogue Seed (15 genres, canonical tags, and 35 published books)
-- Safe to re-run (idempotent upserts).

insert into public.genres (id, name, sort_order) values
  ('fantasy', 'Fantasy', 1),
  ('science-fiction', 'Science Fiction', 2),
  ('mystery-thriller', 'Mystery & Thriller', 3),
  ('romance', 'Romance', 4),
  ('historical-fiction', 'Historical Fiction', 5),
  ('literary-fiction', 'Literary Fiction', 6),
  ('history', 'History', 7),
  ('biography-memoir', 'Biography & Memoir', 8),
  ('business', 'Business', 9),
  ('leadership', 'Leadership', 10),
  ('psychology', 'Psychology', 11),
  ('technology', 'Technology', 12),
  ('science', 'Science', 13),
  ('philosophy', 'Philosophy', 14),
  ('self-development', 'Self Development', 15)
on conflict (id) do update
  set name = excluded.name,
      sort_order = excluded.sort_order;

insert into public.tags (name, created_by)
select t.name, null
from (values
  ('Fantasy'),
  ('Fiction'),
  ('Classic'),
  ('High Fantasy'),
  ('Quest'),
  ('Adventure'),
  ('History'),
  ('Biography'),
  ('Business'),
  ('Leadership'),
  ('Psychology'),
  ('Technology'),
  ('Science'),
  ('Philosophy'),
  ('Nature'),
  ('Mythology')
) as t(name)
where not exists (
  select 1 from public.tags existing
  where existing.created_by is null and lower(existing.name) = lower(t.name)
);

insert into public.catalogue_books (id, title, author, isbn, publication_year, genre_id, description, cover_url, published) values
  ('sapiens', 'Sapiens: A Brief History of Humankind', 'Yuval Noah Harari', '978-0-06-231609-7', 2014, 'history', 'An exploration of how Homo sapiens came to dominate the Earth through shared myths, agriculture, and science.', 'https://covers.openlibrary.org/b/id/8634250-L.jpg', true),
  ('silk-roads', 'The Silk Roads: A New History of the World', 'Peter Frankopan', '978-1-10-191237-9', 2015, 'history', 'A sweeping reassessment of world history centered on the trade routes linking East and West.', 'https://covers.openlibrary.org/b/id/8963642-L.jpg', true),
  ('piranesi', 'Piranesi', 'Susanna Clarke', '978-1-63-557563-7', 2020, 'fantasy', 'An endless house of statues and tides holds a solitary keeper who records its mysteries in his journals.', 'https://covers.openlibrary.org/b/id/10226290-L.jpg', true),
  ('name-of-the-wind', 'The Name of the Wind', 'Patrick Rothfuss', '978-0-75-640407-9', 2007, 'fantasy', 'The tale of Kvothe—musician, arcanist, and legend—recounted in his own words at the Waystone Inn.', 'https://covers.openlibrary.org/b/id/11480483-L.jpg', true),
  ('circe', 'Circe', 'Madeline Miller', '978-0-31-655634-7', 2018, 'fantasy', 'Banished to the island of Aiaia, the goddess Circe hones her witchcraft and crosses paths with Odysseus.', 'https://covers.openlibrary.org/b/id/8739376-L.jpg', true),
  ('earthsea', 'A Wizard of Earthsea', 'Ursula K. Le Guin', '978-0-54-777374-2', 1968, 'fantasy', 'Young Ged travels to the Isle of Roke to learn the true names of all things and face a shadow of his own making.', 'https://covers.openlibrary.org/b/id/13617691-L.jpg', true),
  ('left-hand-of-darkness', 'The Left Hand of Darkness', 'Ursula K. Le Guin', '978-0-44-147812-5', 1969, 'science-fiction', 'A lone human emissary is sent to Winter, an icy alien world whose inhabitants have no fixed gender.', 'https://covers.openlibrary.org/b/id/10618463-L.jpg', true),
  ('dune', 'Dune', 'Frank Herbert', '978-0-44-117271-9', 1965, 'science-fiction', 'Paul Atreides arrives on the desert planet Arrakis, where politics, ecology, and prophecy collide.', 'https://covers.openlibrary.org/b/id/11481354-L.jpg', true),
  ('project-hail-mary', 'Project Hail Mary', 'Andy Weir', '978-0-59-313520-4', 2021, 'science-fiction', 'A lone astronaut awakens millions of miles from home with no memory and the fate of Earth on his shoulders.', 'https://covers.openlibrary.org/b/id/11200092-L.jpg', true),
  ('gone-girl', 'Gone Girl', 'Gillian Flynn', '978-0-30-758837-1', 2012, 'mystery-thriller', 'When Amy Dunne disappears on her fifth wedding anniversary, every clue points uncomfortably close to home.', 'https://covers.openlibrary.org/b/id/8368314-L.jpg', true),
  ('girl-with-the-dragon-tattoo', 'The Girl with the Dragon Tattoo', 'Stieg Larsson', '978-0-30-745454-6', 2005, 'mystery-thriller', 'A disgraced journalist and a brilliant hacker investigate a decades-old disappearance in northern Sweden.', 'https://covers.openlibrary.org/b/id/9274740-L.jpg', true),
  ('pride-and-prejudice', 'Pride and Prejudice', 'Jane Austen', '978-0-14-143951-8', 1813, 'romance', 'Elizabeth Bennet and Fitzwilliam Darcy navigate family pride, social expectations, and first impressions.', 'https://covers.openlibrary.org/b/id/14348537-L.jpg', true),
  ('song-of-achilles', 'The Song of Achilles', 'Madeline Miller', '978-0-06-206062-4', 2011, 'romance', 'A retelling of the Trojan War seen through the devotion between Patroclus and Achilles.', 'https://covers.openlibrary.org/b/id/7098465-L.jpg', true),
  ('wolf-hall', 'Wolf Hall', 'Hilary Mantel', '978-0-80-508068-1', 2009, 'historical-fiction', 'Thomas Cromwell rises from blacksmith’s son to chief minister in the turbulent court of Henry VIII.', 'https://covers.openlibrary.org/b/id/8345848-L.jpg', true),
  ('book-thief', 'The Book Thief', 'Markus Zusak', '978-0-37-584220-7', 2005, 'historical-fiction', 'In 1939 Germany, young Liesel Meminger finds solace in stolen books and shared words.', 'https://covers.openlibrary.org/b/id/15267110-L.jpg', true),
  ('overstory', 'The Overstory', 'Richard Powers', '978-0-39-363552-2', 2018, 'literary-fiction', 'Nine strangers are drawn together by the hidden, centuries-long lives of ancient trees.', 'https://covers.openlibrary.org/b/id/8758252-L.jpg', true),
  ('never-let-me-go', 'Never Let Me Go', 'Kazuo Ishiguro', '978-1-40-007877-6', 2005, 'literary-fiction', 'Kathy looks back on her quiet childhood at Hailsham boarding school and the fate binding its students.', 'https://covers.openlibrary.org/b/id/1047334-L.jpg', true),
  ('gentleman-in-moscow', 'A Gentleman in Moscow', 'Amor Towles', '978-0-67-002619-7', 2016, 'literary-fiction', 'Sentenced to house arrest inside the Metropol Hotel, Count Alexander Rostov builds a rich life within four walls.', 'https://covers.openlibrary.org/b/id/11326818-L.jpg', true),
  ('braiding-sweetgrass', 'Braiding Sweetgrass', 'Robin Wall Kimmerer', '978-1-57-131356-0', 2013, 'biography-memoir', 'A botanist and Indigenous scholar weaves ecological science with traditional teachings of reciprocity with the land.', 'https://covers.openlibrary.org/b/id/7281575-L.jpg', true),
  ('educated', 'Educated', 'Tara Westover', '978-0-39-959050-4', 2018, 'biography-memoir', 'Born to survivalists in the mountains of Idaho, Tara Westover sets foot in a classroom for the first time at seventeen.', 'https://covers.openlibrary.org/b/id/8314077-L.jpg', true),
  ('steve-jobs', 'Steve Jobs', 'Walter Isaacson', '978-1-45-164853-9', 2011, 'biography-memoir', 'An authorized biography chronicling the obsessive craft, vision, and contradictions of Apple’s co-founder.', 'https://covers.openlibrary.org/b/id/12374726-L.jpg', true),
  ('lean-startup', 'The Lean Startup', 'Eric Ries', '978-0-30-788789-4', 2011, 'business', 'How validated learning and rapid experimentation help teams build products people genuinely need.', 'https://covers.openlibrary.org/b/id/7104760-L.jpg', true),
  ('good-to-great', 'Good to Great', 'Jim Collins', '978-0-06-662099-2', 2001, 'business', 'A long-term study of the disciplined people, thought, and action behind enduring companies.', 'https://covers.openlibrary.org/b/id/7431270-L.jpg', true),
  ('leaders-eat-last', 'Leaders Eat Last', 'Simon Sinek', '978-1-59-184532-4', 2014, 'leadership', 'Why teams thrive when leaders create circles of safety, trust, and shared purpose.', 'https://covers.openlibrary.org/b/id/8246311-L.jpg', true),
  ('extreme-ownership', 'Extreme Ownership', 'Jocko Willink & Leif Babin', '978-1-25-006705-0', 2015, 'leadership', 'Principles of accountability and decentralized command applied from high-stakes operations to everyday teams.', 'https://covers.openlibrary.org/b/id/12835042-L.jpg', true),
  ('thinking-fast-and-slow', 'Thinking, Fast and Slow', 'Daniel Kahneman', '978-0-37-427563-1', 2011, 'psychology', 'A landmark tour of the two systems that drive the way we think, judge, and make decisions.', 'https://covers.openlibrary.org/b/id/13290711-L.jpg', true),
  ('mans-search-for-meaning', 'Man''s Search for Meaning', 'Viktor E. Frankl', '978-0-80-701427-1', 1946, 'psychology', 'Psychiatrist Viktor Frankl reflects on survival, human dignity, and the pursuit of meaning.', 'https://covers.openlibrary.org/b/id/8516506-L.jpg', true),
  ('innovators', 'The Innovators', 'Walter Isaacson', '978-1-47-670869-0', 2014, 'technology', 'The story of the collaborative pioneers—from Ada Lovelace to the web—who built the digital age.', 'https://covers.openlibrary.org/b/id/7313659-L.jpg', true),
  ('clean-code', 'Clean Code', 'Robert C. Martin', '978-0-13-235088-4', 2008, 'technology', 'A practical handbook on writing readable, maintainable software with craft and discipline.', 'https://covers.openlibrary.org/b/id/8065615-L.jpg', true),
  ('cosmos', 'Cosmos', 'Carl Sagan', '978-0-34-553943-4', 1980, 'science', 'Carl Sagan traces fifteen billion years of cosmic evolution and humanity’s search for understanding.', 'https://covers.openlibrary.org/b/id/8283901-L.jpg', true),
  ('selfish-gene', 'The Selfish Gene', 'Richard Dawkins', '978-0-19-878860-7', 1976, 'science', 'A lucid account of evolution viewed from the perspective of the gene.', 'https://covers.openlibrary.org/b/id/133936-L.jpg', true),
  ('meditations', 'Meditations', 'Marcus Aurelius', '978-0-14-044933-4', 180, 'philosophy', 'Private journals of the Roman emperor reflecting on Stoic duty, stillness, and character.', 'https://covers.openlibrary.org/b/id/13202688-L.jpg', true),
  ('sophies-world', 'Sophie''s World', 'Jostein Gaarder', '978-0-37-453071-6', 1991, 'philosophy', 'Fourteen-year-old Sophie receives mysterious letters inviting her on a journey through the history of philosophy.', 'https://covers.openlibrary.org/b/id/223463-L.jpg', true),
  ('atomic-habits', 'Atomic Habits', 'James Clear', '978-0-73-521129-2', 2018, 'self-development', 'An actionable framework for compounding tiny daily habits into remarkable long-term change.', 'https://covers.openlibrary.org/b/id/12539702-L.jpg', true),
  ('deep-work', 'Deep Work', 'Cal Newport', '978-1-45-558669-1', 2016, 'self-development', 'Rules for focused success in a distracted world through deliberate, uninterrupted concentration.', 'https://covers.openlibrary.org/b/id/7988607-L.jpg', true)
on conflict (id) do update
  set title = excluded.title,
      author = excluded.author,
      isbn = excluded.isbn,
      publication_year = excluded.publication_year,
      genre_id = excluded.genre_id,
      description = excluded.description,
      cover_url = excluded.cover_url,
      published = excluded.published;

-- Link master catalogue books to canonical tags
with pairs(book_id, tag_name) as (
  values
    ('sapiens', 'History'), ('sapiens', 'Science'), ('sapiens', 'Philosophy'),
    ('silk-roads', 'History'), ('silk-roads', 'Philosophy'),
    ('piranesi', 'Fantasy'), ('piranesi', 'Fiction'),
    ('name-of-the-wind', 'Fantasy'), ('name-of-the-wind', 'High Fantasy'), ('name-of-the-wind', 'Adventure'), ('name-of-the-wind', 'Fiction'),
    ('circe', 'Fantasy'), ('circe', 'Mythology'), ('circe', 'Fiction'),
    ('earthsea', 'Fantasy'), ('earthsea', 'Classic'), ('earthsea', 'Quest'), ('earthsea', 'High Fantasy'),
    ('left-hand-of-darkness', 'Fiction'), ('left-hand-of-darkness', 'Philosophy'), ('left-hand-of-darkness', 'Classic'),
    ('dune', 'Classic'), ('dune', 'Adventure'), ('dune', 'Philosophy'),
    ('project-hail-mary', 'Science'), ('project-hail-mary', 'Adventure'), ('project-hail-mary', 'Fiction'),
    ('gone-girl', 'Fiction'), ('gone-girl', 'Psychology'),
    ('girl-with-the-dragon-tattoo', 'Fiction'), ('girl-with-the-dragon-tattoo', 'Adventure'),
    ('pride-and-prejudice', 'Classic'), ('pride-and-prejudice', 'Fiction'),
    ('song-of-achilles', 'Mythology'), ('song-of-achilles', 'Fiction'),
    ('wolf-hall', 'History'), ('wolf-hall', 'Fiction'),
    ('book-thief', 'History'), ('book-thief', 'Fiction'),
    ('overstory', 'Fiction'), ('overstory', 'Science'), ('overstory', 'Nature'),
    ('never-let-me-go', 'Fiction'), ('never-let-me-go', 'Philosophy'),
    ('gentleman-in-moscow', 'Fiction'), ('gentleman-in-moscow', 'History'),
    ('braiding-sweetgrass', 'Science'), ('braiding-sweetgrass', 'Philosophy'), ('braiding-sweetgrass', 'Biography'), ('braiding-sweetgrass', 'Nature'),
    ('educated', 'Biography'), ('educated', 'Psychology'),
    ('steve-jobs', 'Biography'), ('steve-jobs', 'Technology'), ('steve-jobs', 'Business'),
    ('lean-startup', 'Business'), ('lean-startup', 'Technology'),
    ('good-to-great', 'Business'), ('good-to-great', 'Leadership'),
    ('leaders-eat-last', 'Leadership'), ('leaders-eat-last', 'Business'), ('leaders-eat-last', 'Psychology'),
    ('extreme-ownership', 'Leadership'), ('extreme-ownership', 'Business'),
    ('thinking-fast-and-slow', 'Psychology'), ('thinking-fast-and-slow', 'Science'), ('thinking-fast-and-slow', 'Philosophy'),
    ('mans-search-for-meaning', 'Psychology'), ('mans-search-for-meaning', 'Philosophy'), ('mans-search-for-meaning', 'Biography'),
    ('innovators', 'Technology'), ('innovators', 'History'), ('innovators', 'Biography'),
    ('clean-code', 'Technology'),
    ('cosmos', 'Science'), ('cosmos', 'Philosophy'), ('cosmos', 'History'),
    ('selfish-gene', 'Science'), ('selfish-gene', 'Classic'),
    ('meditations', 'Philosophy'), ('meditations', 'History'), ('meditations', 'Classic'),
    ('sophies-world', 'Philosophy'), ('sophies-world', 'Fiction'),
    ('atomic-habits', 'Psychology'), ('atomic-habits', 'Leadership'),
    ('deep-work', 'Psychology'), ('deep-work', 'Technology')
)
insert into public.catalogue_book_tags (book_id, tag_id)
select p.book_id, t.id
from pairs p
join public.tags t on t.created_by is null and lower(t.name) = lower(p.tag_name)
on conflict do nothing;
