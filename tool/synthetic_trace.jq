# Only the fixed search vocabulary (including one-character reductions).
def action:
  (.id | IN("A","B","d","da","dar","dart","darts")) and
  ((.op == "search" and keys == ["id","op","query"] and
    (.query | IN("d","da","dar","dart","darts","a","r","t","s"))) or
   (.op == "complete" and keys == ["id","op","outcome"] and
    (.outcome | IN("success","error"))));
select(length == 1) | .[0] |
select(keys == ["invariant","scenario","scenarioVersion","schemaVersion","steps"] and
  .scenario == "search.latest-result" and .scenarioVersion == 1 and .schemaVersion == 1 and
  .invariant == "latest-success-remains-visible" and
  (.steps | type == "array" and length <= 10 and all(.[]; action)))
