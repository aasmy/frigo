// https://reallifegoodfood.umn.edu/kitchen-skills-and-tips/cooking-terms-glossary
// https://www.kingarthurbaking.com/blog/2025/05/05/how-to-fold-cake-batter
// https://insights.ehl.edu/cooking-terms
enum KitchenTerm {
  fold(
    'Fold in',
    ['fold in', 'fold', 'folding', 'folding in', 'folded in'],
    'Slide a flexible spatula down the side of the bowl, reach '
        'underneath and lift the mixture over itself. Rotate the bowl and '
        'repeat gently to keep air in the mixture.',
    'For mousse, lift the heavier chocolate mixture over the whipped cream '
        'until the streaks disappear.',
  ),
  simmer(
    'Simmer',
    ['simmer', 'simmering', 'a simmer'],
    'Keep the liquid just below a boil. Look for small bubbles breaking '
        'here and there and a surface that barely moves.',
    'If your tomato sauce is bubbling vigorously, turn down the heat until it '
        'bubbles gently.',
  ),
  boil(
    'Boil',
    ['boil', 'boiling', 'a boil', 'rolling boil', 'a rolling boil'],
    'Bubbles rise continuously and break across the surface. At a rolling '
        'boil the surface keeps moving even when stirred.',
    'Water for pasta should bubble steadily before the pasta goes in.',
  ),
  whisk(
    'Whisk',
    ['whisking', 'whisk', 'whisked'],
    'Move a whisk briskly through a mixture to blend it evenly. A wider '
        'sweeping motion also beats in air.',
    'For a dressing, whisk the vinegar as you slowly pour in the oil to '
        'break it into small droplets.',
  ),
  beat(
    'Beat',
    ['beat', 'beating', 'beaten'],
    'Mix vigorously until the ingredients come together evenly. Continued '
        'beating can also add air.',
    'For pancake batter, beat the eggs in a bowl until the whites and yolks '
        'blend.',
  ),
  whip(
    'Whip',
    ['whip', 'whipping', 'whipped'],
    'Beat a mixture to trap air so it grows in volume and holds its shape.',
    'Whip cold cream until lifting the whisk leaves soft peaks that bend at '
        'the tips.',
  ),
  cream(
    'Cream together',
    [
      'cream together',
      'creaming',
      'creaming together',
      'cream the butter and sugar',
    ],
    'Beat softened butter and sugar together until the mixture looks '
        'lighter and fluffier. The trapped air helps create a lighter crumb.',
    'For a butter cake, scrape the sides of the bowl as you mix so no dense '
        'streaks of butter remain.',
  ),
  knead(
    'Knead',
    ['knead', 'kneading', 'kneaded'],
    'Press, stretch and fold dough to develop structure. In wheat bread '
        'this builds the stretchy gluten network that traps gas.',
    'For bread dough, push it away with the heel of your hand, fold it back '
        'and turn it before repeating.',
  ),
  dice(
    'Dice',
    ['dice', 'dicing', 'diced'],
    'Cut food into small, even cubes. Similar sizes help the pieces cook at '
        'the same rate.',
    'For carrots, cut a flat base, make planks, cut the planks into sticks '
        'and cut across the sticks.',
  ),
  chop(
    'Chop',
    ['chop', 'chopping', 'chopped'],
    'Cut an ingredient into smaller pieces. The pieces can be irregular '
        'unless the recipe specifies a size.',
    'Chop parsley by gathering the leaves and cutting across the pile until '
        'the pieces suit your dish.',
  ),
  mince(
    'Mince',
    ['mince', 'mincing', 'minced'],
    'Cut food into very fine pieces so its flavor spreads through the dish.',
    'For garlic, chop the cloves, gather the pieces into a pile and pass '
        'the knife through again until fine.',
  ),
  slice(
    'Slice',
    ['slice', 'slicing', 'sliced'],
    'Cut across an ingredient to make flat pieces. Keep the thickness even '
        'for more uniform cooking.',
    'Set the cucumber on a stable surface and cut across it for rounds.',
  ),
  grate(
    'Grate',
    ['grate', 'grating', 'grated'],
    'Rub food across a grater to produce shreds or fine particles. The size '
        'of the holes controls the texture.',
    'Use coarse holes for carrot slaw and finer holes for hard cheese over '
        'pasta.',
  ),
  zest(
    'Zest',
    ['zest', 'zesting', 'zested'],
    'Zest is the fragrant colored outer layer of citrus peel. To zest '
        'fruit, remove that layer while leaving the bitter white pith behind.',
    'Rotate the lemon as you skim it over a fine grater. Move to a new patch '
        'as soon as the white layer shows.',
  ),
  saute(
    'Sauté',
    ['saute', 'sauteing', 'sauteed'],
    'Cook food quickly in a lightly greased hot pan. Leave room between the '
        'pieces and move them around as they cook.',
    'Sauté sliced mushrooms in a broad pan so their moisture can escape and '
        'the edges brown.',
  ),
  sear(
    'Sear',
    ['sear', 'searing', 'seared'],
    'Use intense heat to brown the outside of food quickly. Browning alone '
        'cannot tell you whether the center has cooked.',
    'For cauliflower steaks, brown the flat sides in a hot skillet before '
        'finishing the cooking in the oven.',
  ),
  blanch(
    'Blanch',
    ['blanch', 'blanching', 'blanched'],
    'Briefly cook food in boiling water. To stop the cooking quickly, '
        'transfer it to ice water and drain.',
    'For a crisp green bean salad, blanch the beans and cool them promptly '
        'so they keep their snap.',
  ),
  steam(
    'Steam',
    ['steam', 'steaming', 'steamed'],
    'Cook with hot vapor in a covered pot. Keep the food above the water so '
        'it stays out of the liquid.',
    'Put broccoli florets in a steamer basket over simmering water and '
        'cover the pot.',
  ),
  poach(
    'Poach',
    ['poach', 'poaching', 'poached'],
    'Cook gently in hot liquid with very little surface movement. The '
        'gentle heat helps delicate food stay intact.',
    'For poached pears, keep the fruit in gently heated spiced liquid until '
        'tender.',
  ),
  braise(
    'Braise',
    ['braise', 'braising', 'braised'],
    'Cook slowly in a covered pot with liquid coming partway up the food. '
        'Browning the surface first adds flavor.',
    'Brown cabbage wedges, add broth around the base and cover the pan '
        'until the cabbage is tender.',
  ),
  broil(
    'Broil',
    ['broil', 'broiling', 'broiled'],
    'Cook under intense direct heat from above. The exposed surface browns '
        'quickly, so keep watching it.',
    'Finish a casserole under the broiler in a broiler-safe dish until the '
        'top turns golden.',
  ),
  reduce(
    'Reduce',
    ['reducing', 'reduction', 'a reduction', 'reduce', 'reduce a sauce'],
    'Let liquid evaporate from an uncovered pan so the flavor becomes more '
        'concentrated. A sauce often thickens as it reduces.',
    'Simmer a thin tomato sauce uncovered, stirring as it thickens. Taste '
        'before adding any more salt.',
  ),
  deglaze(
    'Deglaze',
    ['deglaze', 'deglazing', 'deglaze the pan', 'deglazing a pan'],
    'Add liquid to loosen browned bits stuck to the pan, then scrape them '
        'into the liquid to form the base of a sauce.',
    'After browning mushrooms, lower the heat and carefully stir in broth, '
        'lifting the browned bits with a wooden spoon.',
  ),
  alDente(
    'Al dente',
    ['al dente'],
    'Pasta cooked al dente is tender with a little resistance when you bite '
        'through it. The center should no longer feel dry or chalky.',
    'Taste a strand while the pasta cooks. If it will finish in hot sauce, '
        'remember it will soften further there.',
  );

  const KitchenTerm(this.title, this.names, this.meaning, this.example);
  final String title;
  final List<String> names;
  final String meaning;
  final String example;

  static final _lookup = {
    for (final term in values)
      for (final name in term.names) name: term,
  };

  static KitchenTerm? find(String name) => _lookup[name];
}
