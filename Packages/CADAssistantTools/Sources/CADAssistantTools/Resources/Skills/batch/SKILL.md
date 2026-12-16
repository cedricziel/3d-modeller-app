---
name: batch
description: Making several edits as one step with the batch tool, such as building a part from many features or setting up an assembly. Load before the first batch call.
---

## Batching edits

- batch runs write tools in order as one edit: one undo step for the user and one rebuild. Use it when you already know several edits you want to make together, such as the features of a new part, a set of instances and their joints, or a rename with the edits that follow from it. Keep using single calls when the next step depends on looking at the result of the last one.
- Each operation is {tool, arguments}, with the same arguments you would pass to that tool on its own. Only write tools can be batched: set_parameter, add_feature, edit_feature, delete_feature, rename_feature, suppress_feature, add_sketch, edit_sketch, add_part, rename_part, delete_part, set_appearance, add_instance, edit_instance, delete_instance, add_joint, edit_joint, delete_joint and move_joint. Read tools, export and batch itself cannot.
- Operations run in order, and each sees what the earlier ones made: a feature added in operation 1 can be the body or face that operation 2 cuts into, and a part added first can get instances after it.
- Each operation is checked as it would be on its own: unknown names, duplicates, bad arguments and expressions that would newly fail are refused. If any operation is refused, nothing is changed, and the error says which operation failed and why. Fix that operation and send the whole batch again.
- Face and edge references are checked against the model as it was before the batch. A joint or sketch on a face made earlier in the same batch is accepted and resolved by the rebuild; if it is wrong, the report shows the joint or feature as failed.
- The result lists what each operation did, then one report: the statuses, bodies and listing changes of the whole batch. Read it as you would after a single write, and fix any failed feature or joint before moving on.
- Keep a batch to one coherent change of up to a few dozen operations, so the user can undo it as one step and you can tell from the report what went wrong.
