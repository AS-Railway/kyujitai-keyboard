import UIKit

private final class CandidateCell: UICollectionViewCell {
    static let font = UIFont.systemFont(ofSize: 20)
    let label = UILabel()
    override init(frame: CGRect) {
        super.init(frame: frame)
        label.font = Self.font
        label.textAlignment = .center
        label.adjustsFontSizeToFitWidth = true
        label.minimumScaleFactor = 0.5
        contentView.addSubview(label)
        contentView.layer.cornerRadius = 6
        isAccessibilityElement = true
        accessibilityTraits = .button
    }
    required init?(coder: NSCoder) { fatalError() }
    override func layoutSubviews() { super.layoutSubviews(); label.frame = contentView.bounds }
    func show(_ s: String, _ on: Bool) {
        label.text = s
        label.textColor = on ? .white : .label
        contentView.backgroundColor = on ? Look.select : .clear
        accessibilityLabel = s
    }
}

/// 広げたとき、候補を左から詰めて並べる
private final class LeftLayout: UICollectionViewFlowLayout {
    override func layoutAttributesForElements(in rect: CGRect) -> [UICollectionViewLayoutAttributes]? {
        guard scrollDirection == .vertical else { return super.layoutAttributesForElements(in: rect) }
        var x: CGFloat = 0, y: CGFloat = -1
        return super.layoutAttributesForElements(in: rect)?.sorted { $0.indexPath < $1.indexPath }.map { a in
            let c = a.copy() as! UICollectionViewLayoutAttributes
            if c.frame.minY != y { x = 0; y = c.frame.minY }
            c.frame.origin.x = x
            x = c.frame.maxX
            return c
        }
    }
}

/// 変換候補。見えている分だけを描く。右端の矢印で全体に広がる。
final class CandidateBar: UIView, UICollectionViewDataSource, UICollectionViewDelegateFlowLayout {
    static let height: CGFloat = 44
    var onChoose: ((Int) -> Void)?
    var onExpand: ((Bool) -> Void)?
    private(set) var expanded = false
    private var items: [String] = []
    private var selected = -1
    private let flow = LeftLayout()
    private lazy var list = UICollectionView(frame: .zero, collectionViewLayout: flow)
    private let arrow = UIButton(type: .system)

    override init(frame: CGRect) {
        super.init(frame: frame)
        flow.scrollDirection = .horizontal
        flow.minimumInteritemSpacing = 0
        flow.minimumLineSpacing = 0
        list.backgroundColor = .clear
        list.showsHorizontalScrollIndicator = false
        list.delaysContentTouches = false
        list.dataSource = self
        list.delegate = self
        list.register(CandidateCell.self, forCellWithReuseIdentifier: "c")
        arrow.setImage(UIImage(systemName: "chevron.down"), for: .normal)
        arrow.tintColor = .label
        arrow.accessibilityLabel = "候補を広げる"
        arrow.addAction(UIAction { [weak self] _ in self.map { $0.expand(!$0.expanded) } }, for: .touchUpInside)
        addSubview(list); addSubview(arrow)
        arrow.isHidden = true
    }
    required init?(coder: NSCoder) { fatalError() }

    override func layoutSubviews() {
        super.layoutSubviews()
        let w: CGFloat = arrow.isHidden ? 0 : 44
        list.frame = CGRect(x: 4, y: 0, width: bounds.width - w - 4, height: bounds.height)
        arrow.frame = CGRect(x: bounds.width - 44, y: 0, width: 44, height: Self.height)
    }

    func show(_ s: [String]) {
        items = s; selected = -1
        arrow.isHidden = s.isEmpty
        if s.isEmpty && expanded { expand(false) }
        list.reloadData()
        list.contentOffset = .zero
        setNeedsLayout()
    }
    func select(_ i: Int) {
        selected = i
        list.reloadData()
        list.layoutIfNeeded()
        if items.indices.contains(i) {
            list.scrollToItem(at: [0, i], at: expanded ? .centeredVertically : .centeredHorizontally, animated: false)
        }
    }
    func expand(_ on: Bool) {
        expanded = on
        flow.scrollDirection = on ? .vertical : .horizontal
        arrow.setImage(UIImage(systemName: on ? "chevron.up" : "chevron.down"), for: .normal)
        arrow.accessibilityLabel = on ? "候補を閉じる" : "候補を広げる"
        onExpand?(on)
        flow.invalidateLayout()
    }

    func collectionView(_ v: UICollectionView, numberOfItemsInSection section: Int) -> Int { items.count }
    func collectionView(_ v: UICollectionView, cellForItemAt p: IndexPath) -> UICollectionViewCell {
        let c = v.dequeueReusableCell(withReuseIdentifier: "c", for: p) as! CandidateCell
        c.show(items[p.item], p.item == selected)
        return c
    }
    func collectionView(_ v: UICollectionView, layout: UICollectionViewLayout, sizeForItemAt p: IndexPath) -> CGSize {
        let w = (items[p.item] as NSString).size(withAttributes: [.font: CandidateCell.font]).width + 28
        return CGSize(width: min(max(w, 46), max(v.bounds.width, 46)), height: Self.height)
    }
    func collectionView(_ v: UICollectionView, didSelectItemAt p: IndexPath) { onChoose?(p.item) }
}
