# Crate Cost

This is an addon for World of Warcraft: Forever.
It shows what a Waylaid Crate costs to fill, on the crate's tooltip.

## Description

A Waylaid Crate can be filled with any one of several bundles, and its tooltip lists them:

    Use: Fill the crate with any bundle from the following list:
    - 20 Strange Dust
    - 4 Greater Magic Essence
    - 6 Small Glimmering Shard
    - 2 Large Glimmering Shard

Normally you would look each of those up on the auction house to see which one is cheapest.
With Crate Cost the prices are added at the bottom of the tooltip:

    Fill cost                              24s
      20 Strange Dust (have 12)            24s
      4 Greater Magic Essence              46s
      6 Small Glimmering Shard             48s
      2 Large Glimmering Shard         60s TSM

(The prices above are made up.)

- Each row is the price of the whole bundle. The cheapest one is green, and `Fill cost` repeats it. If nothing has a price, `Fill cost` says `no prices`.
- Prices are the lowest listing from your last [Auctionator](https://www.curseforge.com/wow/addons/auctionator) scan. For an item Auctionator has never seen, the price is [TradeSkillMaster](https://tradeskillmaster.com)'s minimum buyout and the row says `TSM`.
- `(have 12)` is how many of that item you own, bank included. The price next to it is still for all 20.
- `no price` means neither addon has a price for the item. `unknown item` means the item's name could not be looked up (see Requirements).

It works for crates in your bags and for crates linked in chat. All it does is add lines to the tooltip, so it never buys anything or fills a crate. There are no options and no slash command.

## Requirements

- Auctionator or TradeSkillMaster, for the prices. Either one will do.
- [Polestar](https://github.com/Polestar-Guides/polestar), for the items. The tooltip lists the items by name, and the game can only look up a name it has already seen this session, which usually means an item you are carrying. Crate Cost finds the rest in Polestar's item list. Without Polestar, most bundles you are not carrying show `unknown item`.

Polestar's item list is in English. On a client in another language, expect prices only for items you are carrying.

## Installation

1. Download the ZIP from GitHub (Code > Download ZIP) and extract it.
2. Rename the folder from `CrateCost-main` to `CrateCost`.
3. Move it into `World of Warcraft/_forever_/Interface/AddOns/`.
4. Restart the game.

## Feedback

Bug reports and requests go in the [issue tracker](https://github.com/Kautiontape/CrateCost/issues).
If a crate's tooltip gets no `Fill cost` rows, please include a screenshot of the tooltip.
