;; clojure.core em Clojure, compilado pelo compilador no boot de cada namespace.
;; Primitivas (first, rest, cons, conj, +, map, filter, reduce, range...) vêm do
;; Julia (core.jl, fastpaths.jl); aqui ficam macros e funções derivadas.
;; A ordem importa: cada definição só usa o que já foi definido acima.

;; ---- macros básicas -------------------------------------------------------

(defmacro defn [name & fdecl]
  (if (string? (first fdecl))
    `(def ~name ~(first fdecl) (fn ~name ~@(rest fdecl)))
    `(def ~name (fn ~name ~@fdecl))))

(defmacro defn- [name & fdecl] `(defn ~name ~@fdecl))

(defmacro when [test & body] `(if ~test (do ~@body) nil))
(defmacro when-not [test & body] `(if ~test nil (do ~@body)))
(defmacro if-not [test then else] `(if ~test ~else ~then))

(defmacro and
  ([] true)
  ([x] x)
  ([x & more] `(let [and# ~x] (if and# (and ~@more) and#))))

(defmacro or
  ([] nil)
  ([x] x)
  ([x & more] `(let [or# ~x] (if or# or# (or ~@more)))))

(defmacro cond [& clauses]
  (if (empty? clauses)
    nil
    `(if ~(first clauses) ~(second clauses) (cond ~@(rest (rest clauses))))))

(defmacro -> [x & forms]
  (if (empty? forms)
    x
    (let [f (first forms)
          threaded (if (list? f) `(~(first f) ~x ~@(rest f)) (list f x))]
      `(-> ~threaded ~@(rest forms)))))

(defmacro ->> [x & forms]
  (if (empty? forms)
    x
    (let [f (first forms)
          threaded (if (list? f) `(~@f ~x) (list f x))]
      `(->> ~threaded ~@(rest forms)))))

(defmacro if-let [binding then else]
  `(let [temp# ~(nth binding 1)]
     (if temp# (let [~(nth binding 0) temp#] ~then) ~else)))

(defmacro when-let [binding & body]
  `(let [temp# ~(nth binding 1)]
     (if temp# (let [~(nth binding 0) temp#] ~@body) nil)))

(defmacro doto [x & forms]
  (let [g (gensym)]
    `(let [~g ~x]
       ~@(map (fn [f] (if (list? f) `(~(first f) ~g ~@(rest f)) (list f g))) forms)
       ~g)))

(defmacro while [test & body]
  `(loop [] (when ~test ~@body (recur))))

(defmacro dotimes [binding & body]
  `(let [n# ~(nth binding 1)]
     (loop [~(nth binding 0) 0]
       (when (< ~(nth binding 0) n#) ~@body (recur (inc ~(nth binding 0)))))))

;; ---- predicados e utilidades ----------------------------------------------

(defn not= [& args] (not (apply = args)))
(defn boolean [x] (if x true false))
(defn constantly [x] (fn [& args] x))
(defn complement [f] (fn [& args] (not (apply f args))))
(defn ffirst [x] (first (first x)))
(defn fnext [x] (first (next x)))
(defn nnext [x] (next (next x)))
(defn nfirst [x] (next (first x)))
(defn max [x & more] (reduce (fn [a b] (if (> b a) b a)) x more))
(defn min [x & more] (reduce (fn [a b] (if (< b a) b a)) x more))
(defn abs [x] (if (neg? x) (- x) x))

(defn comp
  ([] identity)
  ([f] f)
  ([f g] (fn [& args] (f (apply g args))))
  ([f g & fs] (reduce comp (list* f g fs))))

(defn partial
  ([f] f)
  ([f a] (fn [& args] (apply f a args)))
  ([f a b] (fn [& args] (apply f a b args)))
  ([f a b & more] (fn [& args] (apply f a b (concat more args)))))

;; ---- sequências -----------------------------------------------------------
;; Resultados são listas/vetores eager (sem lazy seqs, como em core.jl).

(defn ->list [v] (apply list v))

(defn take [n coll]
  (loop [i 0 s (seq coll) acc []]
    (if (and s (< i n))
      (recur (inc i) (next s) (conj acc (first s)))
      (->list acc))))

(defn drop [n coll]
  (loop [i 0 s (seq coll)]
    (if (and s (< i n))
      (recur (inc i) (next s))
      (or s (list)))))

(defn take-while [pred coll]
  (loop [s (seq coll) acc []]
    (if (and s (pred (first s)))
      (recur (next s) (conj acc (first s)))
      (->list acc))))

(defn drop-while [pred coll]
  (loop [s (seq coll)]
    (if (and s (pred (first s)))
      (recur (next s))
      (or s (list)))))

(defn remove [pred coll] (filter (complement pred) coll))
(defn mapv [f & colls] (vec (apply map f colls)))
(defn filterv [pred coll] (vec (filter pred coll)))

(defn mapcat [f & colls] (apply concat (apply map f colls)))

(defn keep [f coll] (filter some? (map f coll)))

(defn repeat [n x] (->list (map (constantly x) (range n))))
(defn repeatedly [n f] (->list (map (fn [_] (f)) (range n))))

(defn some [pred coll]
  (loop [s (seq coll)]
    (when s
      (or (pred (first s)) (recur (next s))))))

(defn every? [pred coll]
  (loop [s (seq coll)]
    (if s
      (if (pred (first s)) (recur (next s)) false)
      true)))

(defn not-any? [pred coll] (not (some pred coll)))
(defn not-every? [pred coll] (not (every? pred coll)))

(defn butlast [coll]
  (let [v (vec coll)]
    (if (< (count v) 2) nil (->list (take (dec (count v)) v)))))

(defn flatten [coll]
  (->list
    (reduce (fn [acc x]
              (if (sequential? x) (into acc (flatten x)) (conj acc x)))
            [] coll)))

(defn interleave [c1 c2]
  (->list
    (loop [a (seq c1) b (seq c2) acc []]
      (if (and a b)
        (recur (next a) (next b) (conj (conj acc (first a)) (first b)))
        acc))))

(defn partition [n coll]
  (loop [s (seq coll) acc []]
    (let [chunk (take n s)]
      (if (= (count chunk) n)
        (recur (drop n s) (conj acc chunk))
        (->list acc)))))

(defn distinct [coll]
  (->list (reduce (fn [acc x] (if (some (fn [y] (= x y)) acc) acc (conj acc x))) [] coll)))

(defn sort-by
  ([keyfn coll] (sort (fn [a b] (< (keyfn a) (keyfn b))) coll))
  ([keyfn cmp coll] (sort (fn [a b] (cmp (keyfn a) (keyfn b))) coll)))

(defn group-by [f coll]
  (reduce (fn [m x] (let [k (f x)] (assoc m k (conj (get m k []) x)))) {} coll))

(defn frequencies [coll]
  (reduce (fn [m x] (assoc m x (inc (get m x 0)))) {} coll))

;; ---- mapas ----------------------------------------------------------------

(defn zipmap [ks vs]
  (loop [m {} ks (seq ks) vs (seq vs)]
    (if (and ks vs)
      (recur (assoc m (first ks) (first vs)) (next ks) (next vs))
      m)))

(defn select-keys [m ks]
  (reduce (fn [acc k] (if (contains? m k) (assoc acc k (get m k)) acc)) {} ks))

(defn merge [& maps]
  (when (some identity maps)
    (reduce (fn [acc m] (into (or acc {}) m)) nil maps)))

(defn get-in
  ([m ks] (get-in m ks nil))
  ([m ks default]
   (loop [m m ks (seq ks)]
     (if ks
       (if (contains? m (first ks)) (recur (get m (first ks)) (next ks)) default)
       m))))

(defn assoc-in [m ks v]
  (let [k (first ks) more (next ks)]
    (if more
      (assoc m k (assoc-in (get m k) more v))
      (assoc m k v))))

(defn update [m k f & args] (assoc m k (apply f (get m k) args)))

(defn update-in [m ks f & args]
  (assoc-in m ks (apply f (get-in m ks) args)))
