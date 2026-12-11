import ReaderCore

@testable import MobileCore

/// The kinds of a place where the built-in kind additions are all on (`extended`) or all off, and the plugins' own
/// kinds on unless `tables` says the table kind is off.
func placeKinds(extended: Bool, tables: Bool = true) -> PlaceKinds {
  let catalog = BuiltInKinds.catalog
  return PlaceKinds(
    catalog, additionsOn: extended ? catalog.switchableAdditions : [],
    kindsOn: catalog.switchableKinds.filter { tables || $0 != Format.table.kind })
}
