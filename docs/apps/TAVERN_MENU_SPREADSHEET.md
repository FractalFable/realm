# Tavern: Menu as a Spreadsheet

Admins bring in a menu from Excel, LibreOffice, Google Sheets, or any program that saves CSV. In the staff app, open **Menu**, then the table button next to **Add category**.

1. **Download** the menu. If it has no items, the file has two example items to replace.
2. Change it, and save it as **CSV UTF-8**.
3. **Choose file**. Tavern shows every mistake with its row, or what would change. Nothing changes before **Import**.

## Columns

One row per item. The first row names the columns, in any order. `en` can be any language code, such as `sl` or `pt-BR`, with one column per language. The download has columns for the languages of the guest app: `en`, `sl`, `de`, `it`, and `hr`. Leave those you do not need empty: guests then see English, or another language that the text has.

| Column | Needed | Holds |
| :--- | :--- | :--- |
| `category_en` | One language | The category. A new name makes a new category |
| `name_en` | One language | The item, up to 120 characters |
| `price` | Yes | `3.80` or `3,80`, also with the sign or code of the currency. No thousands separator |
| `allergens` | Yes | Names from the list below, separated by commas, or `none`. An empty cell is a mistake, so that nobody forgets them |
| `description_en` | No | Up to 1000 characters |
| `station` | No | Who makes the category: `bar` or `kitchen`. New categories are the bar's |
| `currency` | Only on an empty menu | Such as `EUR`. All prices share one |
| `id` | No | Which item this is. The download fills it in; leave it empty for new items |

Allergens: `gluten`, `crustaceans`, `eggs`, `fish`, `peanuts`, `soybeans`, `milk`, `nuts`, `celery`, `mustard`, `sesame`, `sulphites`, `lupin`, `molluscs`, or their names as in the guest app, in any of its languages.

```csv
category_en,category_sl,station,name_en,name_sl,price,currency,allergens
Drinks,Pijače,bar,Lemonade,Limonada,2.90,EUR,none
Food,Hrana,kitchen,Cheese toastie,Sirov toast,5.50,EUR,"gluten, milk"
```

## What an import does

- A row with an `id` from the menu changes that item, also its name and category. Without one, it changes the item with the same name in the same category, or adds a new one.
- The file only adds and changes items. With **The file is the whole menu**, the rest leaves the menu, and the order is that of the file.
- An empty cell takes a translation or a description of an item away. A category needs its translations and station on one row only. A language without a column stays as it is.
- Choices and extras, sold-out marks, stock, and recipes stay with their items, and are not in the file.

A file has at most 1000 items. Cells are separated by commas, semicolons, or tabs.

The format lives in [`menu_csv.dart`](../../packages/tavern_protocol/lib/src/menu_csv.dart). To load a complete menu on the server instead, with options, use the JSON file of [`import-menu`](../../deploy/tavern/README.md).
