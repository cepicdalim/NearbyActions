public enum ScanPolicy {
    public static func shouldScan(isPoweredOn: Bool, isSleeping: Bool, isVisible: Bool, hasSelection: Bool) -> Bool {
        isPoweredOn && !isSleeping && (isVisible || hasSelection)
    }

    public static func shouldProcess(isVisible: Bool, isSelected: Bool) -> Bool {
        isVisible || isSelected
    }

    public static func allowDuplicates(hasSelection: Bool) -> Bool {
        hasSelection
    }
}