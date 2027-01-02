- [api] Rebuild sites for manifest schema 48. An external Lean request keeps
  its written name and origin. Only a resolved request has a `binding` with
  the selected declaration and its evidence. In Lean, use `boundName?` for
  declaration lookup. Unresolved declarations have a null CLI kind and a
  separate missing preview, even when a matching name exists at capture time.
