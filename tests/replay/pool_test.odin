package replay_test

import "core:testing"
import r "godot:replay"

Pool_Visit :: struct {
    index, generation: u32,
    value:             i32,
}

pool_test_fill :: proc(p: ^r.Pool(Counter, $N), values: []i32) -> [N]r.Handle(Counter) {
    ids: [N]r.Handle(Counter)

    for value, i in values {
        ids[i], _ = r.pool_insert(p, Counter{value = value})
    }

    return ids
}

pool_test_visit_copies :: proc(p: r.Pool(Counter, 4)) -> (visits: [4]Pool_Visit, count: int) {
    cursor: r.Pool_Cursor

    for counter, id in r.pool_each(p, &cursor) {
        visits[count] = {id.index, id.generation, counter.value}
        count += 1
    }

    return
}

@(test)
pool_each_visits_live_slots_lowest_first_with_their_handles :: proc(t: ^testing.T) {
    p: r.Pool(Counter, 4)
    ids := pool_test_fill(&p, {10, 11, 12, 13})
    testing.expect(t, r.pool_remove(&p, ids[1]))
    reused, _ := r.pool_insert(&p, Counter{value = 21})
    testing.expect(t, r.pool_remove(&p, ids[3]))
    visits: [4]Pool_Visit
    count := 0
    cursor: r.Pool_Cursor

    for counter, id in r.pool_each(&p, &cursor) {
        visits[count] = {id.index, id.generation, counter.value}
        count += 1
        found, ok := r.pool_get(&p, id)
        testing.expect(t, ok && found == counter)
        counter.value += 100
    }

    testing.expect_value(t, count, 3)
    testing.expect_value(t, visits[0], Pool_Visit{0, 1, 10})
    testing.expect_value(t, visits[1], Pool_Visit{reused.index, reused.generation, 21})
    testing.expect_value(t, visits[1], Pool_Visit{1, 2, 21})
    testing.expect_value(t, visits[2], Pool_Visit{2, 1, 12})
    testing.expect_value(t, p.values[0].value, i32(110))
    testing.expect_value(t, p.values[1].value, i32(121))
    testing.expect_value(t, p.values[2].value, i32(112))

    _, _, more := r.pool_each(&p, &cursor)
    testing.expect(t, !more) // a finished cursor stays finished

    empty: r.Pool(Counter, 4)
    fresh: r.Pool_Cursor
    _, _, visited := r.pool_each(&empty, &fresh)
    testing.expect(t, !visited)
}

@(test)
pool_each_from_the_next_slot_visits_each_pair_once :: proc(t: ^testing.T) {
    p: r.Pool(Counter, 5)
    ids := pool_test_fill(&p, {1, 2, 3, 4})
    testing.expect(t, r.pool_remove(&p, ids[1]))
    pairs: [dynamic][2]i32
    defer delete(pairs)
    outer: r.Pool_Cursor

    for a, a_id in r.pool_each(&p, &outer) {
        inner := r.Pool_Cursor {
            next = int(a_id.index) + 1,
        }

        for b in r.pool_each(&p, &inner) {
            append(&pairs, [2]i32{a.value, b.value})
        }
    }

    testing.expect_value(t, len(pairs), 3)
    testing.expect_value(t, pairs[0], [2]i32{1, 3})
    testing.expect_value(t, pairs[1], [2]i32{1, 4})
    testing.expect_value(t, pairs[2], [2]i32{3, 4})
}

@(test)
pool_each_by_value_visits_copies_in_the_same_order :: proc(t: ^testing.T) {
    p: r.Pool(Counter, 4)
    ids := pool_test_fill(&p, {5, 6, 7})
    testing.expect(t, r.pool_remove(&p, ids[0]))
    visits, count := pool_test_visit_copies(p)
    testing.expect_value(t, count, 2)
    testing.expect_value(t, visits[0], Pool_Visit{1, 1, 6})
    testing.expect_value(t, visits[1], Pool_Visit{2, 1, 7})
}

@(test)
pool_each_survives_removal_of_the_visited_and_later_values :: proc(t: ^testing.T) {
    p: r.Pool(Counter, 5)
    ids := pool_test_fill(&p, {0, 1, 2, 3, 4})
    seen: [dynamic]i32
    defer delete(seen)
    cursor: r.Pool_Cursor

    for counter, id in r.pool_each(&p, &cursor) {
        append(&seen, counter.value)

        if counter.value == 1 {
            testing.expect(t, r.pool_remove(&p, id)) // the visited value
            testing.expect(t, r.pool_remove(&p, ids[3])) // a value not reached yet
        }
    }

    testing.expect_value(t, len(seen), 4)
    testing.expect_value(t, seen[0], i32(0))
    testing.expect_value(t, seen[1], i32(1))
    testing.expect_value(t, seen[2], i32(2))
    testing.expect_value(t, seen[3], i32(4))
    testing.expect_value(t, p.count, u32(3))
    _, removed := r.pool_get(&p, ids[1])
    testing.expect(t, !removed)
}

@(test)
pool_each_visits_an_insert_only_when_its_slot_is_after_the_current_one :: proc(t: ^testing.T) {
    // Slots 0 and 1 are live and 2 is free: the insert lands after the cursor.
    later: r.Pool(Counter, 3)
    pool_test_fill(&later, {0, 1})
    later_seen: [dynamic]i32
    defer delete(later_seen)
    later_cursor: r.Pool_Cursor

    for counter, _ in r.pool_each(&later, &later_cursor) {
        append(&later_seen, counter.value)

        if counter.value == 0 {
            added, ok := r.pool_insert(&later, Counter{value = 9})
            testing.expect(t, ok && added.index == 2)
        }
    }

    testing.expect_value(t, len(later_seen), 3)
    testing.expect_value(t, later_seen[2], i32(9))

    // Replacing the visited value reuses its slot, which the cursor has passed.
    reused: r.Pool(Counter, 3)
    pool_test_fill(&reused, {0, 1, 2})
    reused_seen: [dynamic]i32
    defer delete(reused_seen)
    reused_cursor: r.Pool_Cursor

    for counter, id in r.pool_each(&reused, &reused_cursor) {
        append(&reused_seen, counter.value)

        if counter.value == 1 {
            testing.expect(t, r.pool_remove(&reused, id))
            added, ok := r.pool_insert(&reused, Counter{value = 9})
            testing.expect(t, ok && added.index == id.index && added.generation == id.generation + 1)
        }
    }

    testing.expect_value(t, len(reused_seen), 3)
    testing.expect_value(t, reused_seen[0], i32(0))
    testing.expect_value(t, reused_seen[1], i32(1))
    testing.expect_value(t, reused_seen[2], i32(2))
    testing.expect_value(t, reused.values[1].value, i32(9))
}

@(test)
pool_valid_requires_a_matching_count_and_live_generations :: proc(t: ^testing.T) {
    pool: r.Pool(Counter, 4)
    testing.expect(t, r.pool_valid(pool))
    ids := pool_test_fill(&pool, {1, 2, 3})
    testing.expect(t, r.pool_valid(pool))
    r.pool_remove(&pool, ids[1])
    testing.expect(t, r.pool_valid(pool))

    counted := pool
    counted.count = 3
    testing.expect(t, !r.pool_valid(counted))

    unborn := pool
    unborn.generations[0] = 0
    testing.expect(t, !r.pool_valid(unborn))

    revived := pool
    revived.alive[1] = true
    revived.count += 1
    testing.expect(t, r.pool_valid(revived), "a retired slot keeps its generation")
}
