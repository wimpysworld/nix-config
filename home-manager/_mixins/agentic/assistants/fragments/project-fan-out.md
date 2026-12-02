If another agent launched you, you are a worker. Do not fan out. Do this command's work directly over the area that your packet assigns, then return your results. When your packet names a fallback findings file, also write a copy of your reply to that path. Your reply stays the primary channel, so never return only the file.

As the coordinator:

- Group first-party directories into a bounded set of areas of similar size. Split an area only when it is too large for one worker. Do not launch one worker per nested directory. Exclude git submodules.
- Name the specialist that this command names in every packet. Caller-context execution does not load the command's selected agent.
- Each worker does this command's work over its own area and returns its results in its final reply.
- When this command names a directory for fallback findings, name one fallback file in each packet, `<run-dir>/findings-<area>-<worker-id>.md`, so that no two workers collide.
- When the global worker cap is reached, queue the remaining areas. Launch the next area when a worker completes.
- Wait for each worker's native completion notification. A worker that went idle, or a reply that did not arrive, is not a completion event. When a completed worker returns no results, read its fallback file if one exists. If that file has no results, re-request once. If the second reply also has none, do that area's work yourself.
- Aggregate the results from every area before you write the final output.