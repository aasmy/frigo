"""Offline title and whole-product support for a retrieved recipe."""

import re


def _words(text):
    plain = text.lower().replace("’", "'").replace("&", " and ")
    plain = re.sub(r"\bi'm\b", "i am", plain)
    plain = re.sub(r"\bwe're\b", "we are", plain)
    plain = re.sub(r"\b(i|we)'d\b", r"\1 would", plain)
    plain = re.sub(r"\bwhat's\b", "what is", plain)
    plain = plain.strip().rstrip(".!?")
    if not re.fullmatch("[a-z ,-]+", plain):
        return ()
    return tuple(re.findall("[a-z]+", plain))


def shared_language(rows, ids):
    """Fit on affirmative training records only, independent of the test menu."""
    by_dish = {key: set() for key in ids}
    if len(by_dish) < 2 or "other" in by_dish:
        raise ValueError("Need distinct positive recipe labels")
    for row in rows:
        label = row["label"]
        if label == "other":
            continue
        if label not in by_dish:
            raise ValueError("Unexpected training label")
        by_dish[label].update(_words(row["question"]))
    if not all(by_dish.values()):
        raise ValueError("Missing affirmative questions")
    return frozenset.intersection(*(frozenset(s) for s in by_dish.values()))


_REQUEST = frozenset(
    "make making prepare preparing cook cooking show teach recipe method "
    "instructions directions steps guide walk suggest tell explain".split()
)


class Phrases:
    def __init__(self, dishes, vocabulary):
        self.words = frozenset(vocabulary)
        self.titles = {}
        self.products = {}
        for dish in dishes:
            title = _words(dish.title)
            products = tuple(_words(p) for p in dish.ingredients)
            if (dish.id in self.titles or not title or not products
                    or not all(products)):
                raise ValueError("Invalid dish or duplicate recipe ID")
            self.titles[dish.id] = title
            self.products[dish.id] = products

    def _covered(self, words, products):
        # Try all segmentations in case a shorter product overlaps a longer one.
        reachable = {0}
        for start, word in enumerate(words):
            if start not in reachable:
                continue
            if word in self.words:
                reachable.add(start + 1)
            for phrase in products:
                end = start + len(phrase)
                if words[start:end] == phrase:
                    reachable.add(end)
        return len(words) in reachable

    def supports(self, text, candidate):
        if not isinstance(text, str) or not 1 <= len(text) <= 180:
            return False
        tokens = _words(text)
        hits = [(key, start, start + len(title))
                for key, title in self.titles.items()
                for start in range(len(tokens) - len(title) + 1)
                if tokens[start:start + len(title)] == title]
        if len(hits) != 1 or hits[0][0] != candidate:
            return False
        _, i, j = hits[0]
        before, after = tokens[:i], tokens[j:]
        products = self.products[candidate]
        return (not _REQUEST.isdisjoint(before + after)
                and self._covered(before, products)
                and self._covered(after, products))
