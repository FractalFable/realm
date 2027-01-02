;; What `lib/src/fast_sums_web.dart` has as Base64. After a change, in an
;; empty folder with `npm i wabt`:
;;   npx wat2wasm fast_sums.wat -o sums.wasm
;;   base64 -w 72 sums.wasm
(module
  (memory (export "memory") 1)

  ;; Adds rows of numbers to those at $to, each row times its amount. At $places
  ;; is where each row starts, and at $amounts how much it counts.
  (func (export "add") (param $places i32) (param $amounts i32) (param $count i32) (param $to i32) (param $bytes i32)
    (local $i i32) (local $a i32) (local $b i32) (local $c i32) (local $d i32)
    (local $x v128) (local $y v128) (local $z v128) (local $w v128)
    (block $rest
      (loop $four
        (br_if $rest (i32.lt_u (local.get $count) (i32.const 4)))
        (local.set $a (i32.load (local.get $places)))
        (local.set $b (i32.load offset=4 (local.get $places)))
        (local.set $c (i32.load offset=8 (local.get $places)))
        (local.set $d (i32.load offset=12 (local.get $places)))
        (local.set $x (v128.load32_splat (local.get $amounts)))
        (local.set $y (v128.load32_splat offset=4 (local.get $amounts)))
        (local.set $z (v128.load32_splat offset=8 (local.get $amounts)))
        (local.set $w (v128.load32_splat offset=12 (local.get $amounts)))
        (local.set $i (i32.const 0))
        (loop $next
          (v128.store (i32.add (local.get $to) (local.get $i))
            (f32x4.add
              (f32x4.add
                (f32x4.add (v128.load (i32.add (local.get $to) (local.get $i)))
                  (f32x4.mul (local.get $x) (v128.load (i32.add (local.get $a) (local.get $i)))))
                (f32x4.mul (local.get $y) (v128.load (i32.add (local.get $b) (local.get $i)))))
              (f32x4.add
                (f32x4.mul (local.get $z) (v128.load (i32.add (local.get $c) (local.get $i))))
                (f32x4.mul (local.get $w) (v128.load (i32.add (local.get $d) (local.get $i)))))))
          (v128.store offset=16 (i32.add (local.get $to) (local.get $i))
            (f32x4.add
              (f32x4.add
                (f32x4.add (v128.load offset=16 (i32.add (local.get $to) (local.get $i)))
                  (f32x4.mul (local.get $x) (v128.load offset=16 (i32.add (local.get $a) (local.get $i)))))
                (f32x4.mul (local.get $y) (v128.load offset=16 (i32.add (local.get $b) (local.get $i)))))
              (f32x4.add
                (f32x4.mul (local.get $z) (v128.load offset=16 (i32.add (local.get $c) (local.get $i))))
                (f32x4.mul (local.get $w) (v128.load offset=16 (i32.add (local.get $d) (local.get $i)))))))
          (br_if $next (i32.lt_u (local.tee $i (i32.add (local.get $i) (i32.const 32))) (local.get $bytes))))
        (local.set $places (i32.add (local.get $places) (i32.const 16)))
        (local.set $amounts (i32.add (local.get $amounts) (i32.const 16)))
        (local.set $count (i32.sub (local.get $count) (i32.const 4)))
        (br $four)))
    (block $end
      (loop $one
        (br_if $end (i32.eqz (local.get $count)))
        (local.set $a (i32.load (local.get $places)))
        (local.set $x (v128.load32_splat (local.get $amounts)))
        (local.set $i (i32.const 0))
        (loop $next
          (v128.store (i32.add (local.get $to) (local.get $i))
            (f32x4.add (v128.load (i32.add (local.get $to) (local.get $i)))
              (f32x4.mul (local.get $x) (v128.load (i32.add (local.get $a) (local.get $i))))))
          (br_if $next (i32.lt_u (local.tee $i (i32.add (local.get $i) (i32.const 16))) (local.get $bytes))))
        (local.set $places (i32.add (local.get $places) (i32.const 4)))
        (local.set $amounts (i32.add (local.get $amounts) (i32.const 4)))
        (local.set $count (i32.sub (local.get $count) (i32.const 1)))
        (br $one))))

  ;; The sum of the products of two rows. Of the first, only what is above 0 counts.
  (func (export "match") (param $a i32) (param $b i32) (param $bytes i32) (result f32)
    (local $i i32) (local $s v128)
    (loop $next
      (local.set $s (f32x4.add (local.get $s)
        (f32x4.mul
          (f32x4.pmax (v128.const f32x4 0 0 0 0) (v128.load (i32.add (local.get $a) (local.get $i))))
          (v128.load (i32.add (local.get $b) (local.get $i))))))
      (br_if $next (i32.lt_u (local.tee $i (i32.add (local.get $i) (i32.const 16))) (local.get $bytes))))
    (f32.add
      (f32.add (f32x4.extract_lane 0 (local.get $s)) (f32x4.extract_lane 1 (local.get $s)))
      (f32.add (f32x4.extract_lane 2 (local.get $s)) (f32x4.extract_lane 3 (local.get $s)))))
)
